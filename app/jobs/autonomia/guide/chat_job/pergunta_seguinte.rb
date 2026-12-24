# O que a pessoa escreveu durante o trabalho e o Guia não respondeu vira a pergunta seguinte (extraído de `ChatJob`, que
# passou do teto de tamanho).
module Autonomia::Guide::ChatJob::PerguntaSeguinte
  private

  def seguir(adiante, pergunta)
    seguinte = adiante.last['id']
    ja_andando = que_ja_anda(adiante, pergunta)
    return ja_andando if ja_andando

    adiante[0...-1].each { |junta| ::Autonomia::Guide::Turno.juntar(junta['id'], seguinte) }
    ::Autonomia::Guide::Turno.reabrir(seguinte)
    self.class.enfileirar(seguinte, pergunta_seguinte(seguinte, adiante, pergunta))
    apontar_para(seguinte, adiante[0...-1])
    { 'seguinte' => seguinte, 'tardias' => adiante.pluck('id') }
  rescue StandardError => e
    # A resposta deste pedido sai mesmo assim. A pergunta seguinte termina em falha: ao reabrir a conversa, a tela
    # mostra as mensagens com o "Tentar de novo", em vez de esperar um trabalho que não existe.
    Rails.logger.error("[autonomia][guide][chat_job] pergunta seguinte pedido=#{seguinte} mensagens=#{adiante.size} #{e.class}")
    ::Autonomia::Guide::Turno.nao_entrou_na_fila(seguinte, e) if seguinte
    {}
  end

  # A pergunta seguinte já está na fila: um erro aqui não a torna "não enviada". A tela sabe dela por `tardias`.
  def apontar_para(seguinte, juntas)
    juntas.each { |junta| ::Autonomia::Guide::Pedido.concluir(junta['id'], { 'junto_de' => seguinte }) }
  rescue StandardError => e
    Rails.logger.warn("[autonomia][guide][chat_job] juntas da pergunta seguinte pedido=#{seguinte} #{e.class}")
  end

  # O encerramento parou depois de mandar a pergunta seguinte e antes de fechar este pedido (#4083): ela já anda, e não
  # abre outra vez. O que a pessoa escreveu nesse meio-tempo entra no trabalho dela; se ela já terminou, `adiante` fica
  # só com o que falta, e a última vira outra pergunta. -> o mesmo que `seguir`, ou nil quando ainda há o que mandar.
  def que_ja_anda(adiante, pergunta)
    ultima = adiante.rindex { |junta| ::Autonomia::Guide::Retomada.aberto?(junta['id']) || ::Autonomia::Guide::Pedido.encerrado?(junta['id']) }
    return if ultima.nil?

    seguinte = adiante[ultima]['id']
    faltam = adiante.drop(ultima + 1).drop_while { |junta| entrou_no_seguinte?(seguinte, junta, pergunta) }
    return { 'seguinte' => seguinte, 'tardias' => adiante.pluck('id') } if faltam.empty?

    adiante.replace(faltam)
    nil
  end

  def entrou_no_seguinte?(seguinte, junta, pergunta)
    return true if ::Autonomia::Guide::Turno.find_by(pedido_id: junta['id'])&.junto_de == seguinte

    ::Autonomia::Guide::Pedido.acrescentar(seguinte, account: Account.find(pergunta['account_id']), user: User.find(pergunta['user_id']),
                                                     nova: junta['id'], mensagem: junta['texto'],
                                                     arquivos: junta['arquivos'], onde: junta['onde']) do
      ::Autonomia::Guide::Turno.juntar(junta['id'], seguinte)
    end
  rescue ::Autonomia::Guide::Pedido::TravaOcupada, Redis::BaseError
    # O Redis pode ter gravado antes de falhar. Se a mensagem não entrou, ela vira pergunta própria, em vez de se perder.
    return false unless ::Autonomia::Guide::Pedido.na_fila?(seguinte, junta['id'])

    ::Autonomia::Guide::Turno.juntar(junta['id'], seguinte)
    true
  end

  # A mesma pessoa e idioma; o texto é o que ela escreveu, e o histórico já traz a resposta que acabou de sair.
  # Os anexos da pergunta anterior o Guia não relê; os que foram junto das mensagens novas, sim (#4083).
  # A tela é a da última mensagem; a que foi escrita antes, noutra tela, leva a sua em `escritas_antes`.
  def pergunta_seguinte(seguinte, adiante, pergunta)
    conversa = ::Autonomia::Guide::Turno.find_by(pedido_id: seguinte)&.conversa
    novos = adiante.flat_map { |junta| Array(junta['arquivos']) }.uniq - Array(pergunta['arquivos'])
    onde = adiante.last['onde']
    pergunta.merge('mensagem' => adiante.pluck('texto').join("\n\n"), 'arquivos' => novos,
                   'escritas_antes' => escritas_noutra_tela(adiante, onde),
                   'historico' => conversa ? conversa.historico(exceto: seguinte) : pergunta['historico'],
                   **::Autonomia::Guide::OndeEscreveu.na_pergunta(onde))
  end

  # As da mesma tela vão juntas: a seleção é lida uma vez só. A ordem distingue duas mensagens de texto igual.
  def escritas_noutra_tela(adiante, onde)
    escritas = adiante.each_with_index.map { |junta, indice| { 'ordem' => indice + 1, **junta.slice('texto', 'onde') } }
    noutra = escritas.select { |escrita| escrita['onde'].present? && escrita['onde'] != onde }
    noutra.group_by { |escrita| escrita['onde'] }
          .map { |tela, juntas| { 'mensagens' => juntas.map { |escrita| escrita.slice('ordem', 'texto') }, 'onde' => tela } }
  end
end
