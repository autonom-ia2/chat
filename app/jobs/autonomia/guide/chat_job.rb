# Responde uma pergunta ao Guia fora da requisição (issue #572).
#
# Existe porque o `rack-timeout` de produção mata qualquer requisição aos 15
# segundos, e cada ida ao gpt-5.6-sol leva de 3 a 5. Dentro da requisição cabia
# uma leitura; uma pergunta que pedisse a segunda morria com erro 500. Aqui não
# há requisição para morrer, e o Guia lê quantas vezes precisar.
#
# Roda na fila `medium`, como a geração de e-mail, que faz o mesmo tipo de
# trabalho. Ocupa uma thread do Sidekiq enquanto pensa — e NENHUMA do painel.
#
# #861 — depois de responder, grava no turno da conversa a resposta e o
# diagnóstico do pedido (`Registro`). Aqui, e não durante o Guia: dentro de
# `Diario.gravando` toda escrita vira mudança do Guia, e o desfazer levaria junto
# o próprio registro.
class Autonomia::Guide::ChatJob < ApplicationJob
  # As tentativas ou o tempo de recomeçar acabaram: a pessoa recebe o aviso, com o que o Guia já tinha feito.
  class Esgotado < StandardError; end

  queue_as :medium

  attr_reader :registro

  # A pergunta é de uma pessoa, num momento. Repetir sozinho, minutos depois,
  # entregaria uma resposta que ela já desistiu de esperar — e a tela só busca
  # durante a validade do pedido. Falhou, falhou: a tela diz, e ela pergunta de
  # novo se quiser.
  discard_on(StandardError) { |job, error| job.send(:falhou, error) }

  # `pergunta` traz quem perguntou, o quê, o histórico da conversa, a tela em
  # que a pessoa estava e o idioma dela. O idioma vem da requisição: a frase do
  # botão de confirmar e o aviso de que apagar não tem volta saem do I18n, e o
  # job não herda o idioma de ninguém.
  #
  # #4083 — um pedido anda uma vez de cada vez (`Retomada.com_vez`). O job que volta depois de um deploy continua dele: o
  # que já foi feito não se repete, e a resposta que já tinha saído é a que vale.
  def perform(pedido_id, pergunta)
    ::Autonomia::Guide::Retomada.com_vez(pedido_id) do |tentativa|
      cuidar(pedido_id, pergunta, tentativa)
    rescue StandardError => e
      # Ainda com a vez: solta antes de gravar a falha, outro job veria o pedido em aberto e recomeçaria.
      falhou(e)
    end
  end

  # A pergunta fica guardada antes de ir para a fila: é dela que o vigia recomeça se o job se perder, ou se a fila não o
  # aceitar.
  def self.enfileirar(pedido_id, pergunta)
    ::Autonomia::Guide::Retomada.guardar(pedido_id, pergunta)
    begin
      perform_later(pedido_id, pergunta)
      ::Autonomia::Guide::Retomada.entrou_na_fila(pedido_id)
    rescue Redis::BaseError, RedisClient::Error => e
      Rails.logger.warn("[autonomia][guide][chat_job] fila pedido=#{pedido_id} #{e.class}")
    end
  end

  private

  def cuidar(pedido_id, pergunta, tentativa)
    return ::Autonomia::Guide::Retomada.esquecer(pedido_id) if ::Autonomia::Guide::Pedido.encerrado?(pedido_id)

    # O pedido que veio da versão de antes do deploy não passou por `enfileirar`: o vigia passa a conhecê-lo aqui.
    ::Autonomia::Guide::Retomada.guardar(pedido_id, pergunta) unless ::Autonomia::Guide::Retomada.aberto?(pedido_id)
    # Falha antes da primeira tentativa é do envio, e não do Guia: ninguém respondeu ainda.
    ::Autonomia::Guide::Turno.reabrir(pedido_id) if tentativa == 1 && ::Autonomia::Guide::Turno.falhou?(pedido_id)
    return if entregar_a_guardada(pedido_id, pergunta)

    retomar(pedido_id, tentativa) if tentativa > 1
    atender(pedido_id, pergunta)
  end

  def atender(pedido_id, pergunta)
    @registro = ::Autonomia::Guide::Registro.new(enfileirado_em: enqueued_at)
    account = Account.find_by(id: pergunta['account_id'])
    user = User.find_by(id: pergunta['user_id'])
    return sem_dono(pedido_id) if account.nil? || user.nil?

    resultado = @registro.ativo do
      I18n.with_locale(pergunta['locale']) { responder(account, user, pedido_id, pergunta) }
    end
    ::Autonomia::Guide::Retomada.conferir_vez_do_desfecho!
    # Daqui em diante a resposta existe: um erro no fim do turno não pode reescrevê-la como falha.
    @resultado = resultado
    ::Autonomia::Guide::Turno.concluir(pedido_id, resultado.to_h, diagnostico_de(resultado))
    entregar(pedido_id, pergunta)
  end

  def entregar(pedido_id, pergunta)
    encerrar(pedido_id, pergunta, respondeu: respondeu?(@resultado)) { |seguinte| fechar(pedido_id, seguinte) }
  end

  # O processo caiu depois de gravar a resposta e antes de avisar a tela. -> se havia resposta guardada.
  def entregar_a_guardada(pedido_id, pergunta)
    turno = ::Autonomia::Guide::Turno.find_by(pedido_id: pedido_id)
    return false unless turno&.respondido?

    @resultado = turno.resultado
    entregar(pedido_id, pergunta)
    true
  end

  def retomar(pedido_id, tentativa)
    raise Esgotado unless ::Autonomia::Guide::Retomada.da_tempo?(pedido_id, tentativa)

    Rails.logger.info("[autonomia][guide][chat_job] retomado pedido=#{pedido_id} tentativa=#{tentativa}")
    ::Autonomia::Guide::Pedido.devolver_lidas(pedido_id)
  end

  def falhou(error)
    pedido_id, pergunta = arguments
    Rails.logger.error("[autonomia][guide][chat_job] pedido=#{pedido_id} #{error.class}: #{error.message}\n" \
                       "#{Array(error.backtrace).first(5).join("\n")}")
    # O pedido já saiu, com a pergunta seguinte: encerrar outra vez, com as filas limpas, a apagaria.
    return if ::Autonomia::Guide::Pedido.encerrado?(pedido_id)

    ::Autonomia::Guide::Retomada.conferir_vez_do_desfecho!
    turno_falhou(pedido_id, error) unless @resultado
    encerrar(pedido_id, pergunta, respondeu: @resultado.present? && respondeu?(@resultado)) { |seguinte| fechar(pedido_id, seguinte) }
  rescue StandardError => e
    # Sem a trava, ao menos a tela para de esperar.
    Rails.logger.error("[autonomia][guide][chat_job] encerrar pedido=#{pedido_id} #{e.class}")
    fechar_sem_fila(pedido_id)
  end

  # Último recurso: nem a fila andou. Com o Redis fora, nada grava — o pedido segue esperando e a tela para no prazo.
  def fechar_sem_fila(pedido_id)
    fechar(pedido_id)
  rescue StandardError => e
    Rails.logger.error("[autonomia][guide][chat_job] fechar pedido=#{pedido_id} #{e.class}")
  end

  # Só a classe do erro: a mensagem pode trazer o prompt ou dado da conta.
  def turno_falhou(pedido_id, error)
    ::Autonomia::Guide::Turno.falhar(pedido_id, (registro || ::Autonomia::Guide::Registro.new).diagnostico(erro: error.class.name))
  end

  # O pedido sai com a resposta do Guia quando ela existe — mesmo que o fim do turno tenha dado erro. Sair como
  # falha faria a tela oferecer "Tentar de novo" para um turno que pode já ter mexido na conta.
  def fechar(pedido_id, seguinte = {})
    return ::Autonomia::Guide::Pedido.falhar(pedido_id, seguinte.merge(feito_no_turno(pedido_id))) unless @resultado

    ::Autonomia::Guide::Pedido.concluir(pedido_id, @resultado.to_h.merge(seguinte))
  end

  # O que o turno fez antes de cair: o que mudou na conta (#4083), a tarefa longa que planejou (#936) e a revisão de
  # conversas que começou (#3158, B8b). A tela mostra os cartões e não oferece "Tentar de novo", que faria tudo outra vez.
  def feito_no_turno(pedido_id)
    turno = ::Autonomia::Guide::Turno.find_by(pedido_id: pedido_id)
    { 'execucao' => turno&.execucao_para_tela, 'tarefa' => turno&.tarefa_para_tela, 'revisao' => turno&.revisao_para_tela }.compact
  rescue StandardError => e
    Rails.logger.warn("[autonomia][guide][chat_job] feito no turno pedido=#{pedido_id} #{e.class}")
    {}
  end

  # O Guia respondeu de fato: as mensagens que ele leu no meio do trabalho foram respondidas junto. O texto que o servidor
  # montou só conta o que foi feito (`Chat#pelo_feito`): elas seguem adiante e viram a pergunta seguinte.
  def respondeu?(resultado)
    resultado.available == true && resultado.text.present? && !resultado.do_servidor
  end

  # O "pronto" do pedido sai com a fila de mensagens travada (`Pedido.com_trava`): o que a pessoa escreveu durante o
  # turno não se perde. O que o Guia não respondeu vira a pergunta seguinte, que roda logo depois desta e já lê esta
  # resposta no histórico; a tela sabe dela por `seguinte`. Trava ocupada: encaminha mesmo assim, sem ela — uma
  # mensagem que chegue nesse instante pode ficar sem resposta, mas as que já estão na fila não.
  #
  # As filas só são limpas com o pedido fechado (#4083): o processo que cair antes disso as deixa para a retomada.
  def encerrar(pedido_id, pergunta, respondeu:)
    ::Autonomia::Guide::Pedido.com_trava_ate_abrir(pedido_id) { yield encaminhar(pedido_id, pergunta, respondeu) }
    ::Autonomia::Guide::Pedido.limpar_filas(pedido_id)
  rescue ::Autonomia::Guide::Pedido::TravaOcupada
    Rails.logger.error("[autonomia][guide][chat_job] trava ocupada no fim do turno pedido=#{pedido_id}")
    yield encaminhar(pedido_id, pergunta, respondeu)
    ::Autonomia::Guide::Pedido.limpar_filas(pedido_id)
  end

  # Lidas e respondidas ficam juntas deste pedido (o turno delas já é `junto` dele). Lidas sem resposta (falha,
  # resposta retida) e as que chegaram depois da última rodada seguem adiante.
  # -> { 'seguinte' => pedido que vai responder, 'tardias' => pedidos das mensagens que ele cobre } ou {}.
  def encaminhar(pedido_id, pergunta, respondeu)
    lidas = ::Autonomia::Guide::Pedido.lidas(pedido_id)
    lidas.each { |junta| ::Autonomia::Guide::Pedido.concluir(junta['id'], { 'junto_de' => pedido_id }) } if respondeu
    adiante = (respondeu ? [] : lidas) + ::Autonomia::Guide::Pedido.juntas(pedido_id)
    adiante.empty? ? {} : seguir(adiante, pergunta)
  end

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

  def responder(account, user, pedido_id, pergunta)
    ::Autonomia::Guide::Chat.new(account: account, user: user, message: pergunta['mensagem'],
                                 history: pergunta['historico'], route_context: pergunta['tela'],
                                 route_params: pergunta['parametros'], tela: pergunta['contexto_tela'],
                                 escritas_antes: pergunta['escritas_antes'],
                                 arquivos: pergunta['arquivos'], registro: @registro, pedido_id: pedido_id,
                                 turno_id: ::Autonomia::Guide::Turno.where(pedido_id: pedido_id).pick(:id)).perform
  end

  def sem_dono(pedido_id)
    ::Autonomia::Guide::Pedido.falhar(pedido_id)
    ::Autonomia::Guide::Turno.falhar(pedido_id, ::Autonomia::Guide::Registro.new.diagnostico(erro: 'sem_conta_ou_pessoa'))
  end

  # O Guia fora do ar (`Chat#unavailable`) não levanta: devolve "indisponível".
  # O registro diz isso, para não parecer resposta.
  def diagnostico_de(resultado)
    @registro.diagnostico(erro: (resultado.available ? nil : 'indisponivel'))
  end
end
