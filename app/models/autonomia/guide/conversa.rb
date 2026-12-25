# Uma conversa de uma pessoa com o Guia, numa conta (#861).
#
# Antes ela vivia só na memória do navegador: recarregar a página apagava tudo,
# e o Guia esquecia o assunto. Agora a tela reabre a conversa atual e lista as
# anteriores, e o histórico que o Guia lê sai daqui, montado no servidor.
#
# É de QUEM perguntou: as respostas saíram com a permissão dela, e outra pessoa
# da mesma conta não lê — nem sabe que a conversa existe (404, como `Pedido`).
#
# Fica guardada sem prazo: não há limpeza automática (decisão do Rodrigo,
# 03/10/2026). Só sai quando a pessoa apaga, pelo histórico do painel.
class Autonomia::Guide::Conversa < ApplicationRecord
  self.table_name = 'autonomia_guide_conversations'

  TAMANHO_DO_TITULO = 120

  belongs_to :account
  belongs_to :user
  has_many :turnos, -> { order(:created_at, :id) }, class_name: 'Autonomia::Guide::Turno',
                                                    foreign_key: :conversation_id, inverse_of: :conversa,
                                                    dependent: :delete_all

  scope :de, ->(account, user) { where(account: account, user: user) }
  scope :recentes, -> { order(updated_at: :desc, id: :desc) }

  # O título é a primeira pergunta, cortada. Sem IA: custaria uma chamada por
  # conversa para algo que a pessoa reconhece pela própria frase.
  def self.titulo_para(pergunta)
    pergunta.to_s.squish.truncate(TAMANHO_DO_TITULO)
  end

  # O que o Guia lê como conversa: as idas e voltas até aqui, na ordem em que
  # aconteceram. Só entra resposta de verdade — o aviso de "não consegui" que a
  # tela mostra não é fala do Guia.
  #
  # A mensagem que a pessoa mandou enquanto o Guia trabalhava (`Turno::JUNTO`) entra no lugar do turno que a
  # respondeu, na ordem em que ela escreveu e antes da resposta: é assim que o modelo entende que a resposta já
  # cuidou dela. Junta cujo turno ficou fora da janela entra sozinha, como fala da pessoa.
  #
  # A resposta dada com um acesso que a pessoa não tem mais fica fora; a pergunta dela, não (`AcessoDoTurno`).
  #
  # `exceto`: o pedido que vai ser respondido agora fica fora, com as mensagens juntas a ele — elas são a pergunta.
  #
  # `limite` conta só o que a pessoa escreveu e o que o Guia respondeu. O aviso entra à parte e no lugar dele: vinte
  # avisos depois da última pergunta apagavam a conversa inteira. O corte por quantidade é só este; o `Chat` não repete.
  def historico(limite: ::Autonomia::Guide::Chat::MAX_HISTORY, exceto: nil)
    recentes = do_historico(turnos.sem_a_fila.where.not(::Autonomia::Guide::AvisosNoHistorico::E_AVISO)).limit(limite).reverse
    ditas = falas(recentes, exceto).sort_by(&:first).last(limite)
    (ditas + avisos(recentes, ditas)).sort_by(&:first).map(&:last)
  end

  def resumo
    { 'id' => id, 'titulo' => titulo, 'atualizada_em' => updated_at.iso8601 }
  end

  # O painel segue o acesso de hoje: o turno respondido com um acesso perdido não aparece. O turno sem marca, de antes
  # dela existir, continua na tela.
  def para_tela
    { 'id' => id, 'titulo' => titulo, 'atualizada_em' => updated_at.iso8601,
      'turnos' => na_vez(turnos_na_tela) }
  end

  private

  # Do mais novo para o mais antigo, só com o que o histórico lê.
  def do_historico(escopo)
    escopo.reorder(created_at: :desc, id: :desc)
          .select(:id, :pedido_id, :pergunta, :resposta, :diagnostico, :status, :created_at)
  end

  # As falas da pessoa e as respostas, cada uma com o lugar dela na conversa.
  def falas(recentes, exceto)
    pais = recentes.reject(&:junto_de).map(&:pedido_id)
    juntas = recentes.select(&:junto_de).group_by(&:junto_de)
    recentes.flat_map { |turno| mensagens_no_historico(turno, pais, juntas, exceto) }
  end

  # O aviso de uma pergunta que já saiu pelo limite sai com ela.
  def avisos(recentes, ditas)
    a_vista = ditas.empty? ? recentes : recentes.select { |turno| (lugar(turno) <=> ditas.first.first) >= 0 }
    escolhidos = ::Autonomia::Guide::AvisosNoHistorico.new(turnos, acesso).escolher(a_vista.map(&:id))
    do_historico(turnos.where(id: escolhidos)).flat_map { |turno| mensagens_de(turno).map { |mensagem| [lugar(turno), mensagem] } }
  end

  # `ordem`: a pergunta vem antes da resposta.
  def lugar(turno, ordem = 0) = [turno.created_at, turno.id, ordem]

  def mensagens_no_historico(turno, pais, juntas, exceto)
    pai = turno.junto_de
    return [] if exceto.present? && [turno.pedido_id, pai].include?(exceto)
    return [] if pai && pais.include?(pai)
    return perguntas([turno]) if pai

    com_juntas(turno, juntas[turno.pedido_id])
  end

  # Cada fala fica onde a pessoa a escreveu, e a resposta depois da última que ela cobre: o aviso que chegou no meio do
  # trabalho aparece antes do que ela escreveu sobre ele.
  def com_juntas(turno, juntas)
    escritas = [turno, *juntas].sort_by { |escrita| lugar(escrita) }
    respostas = mensagens_de(turno).select { |mensagem| mensagem[:role] == 'assistant' }
    perguntas(escritas) + respostas.map { |resposta| [lugar(escritas.last, 1), resposta] }
  end

  # A resposta do fim de uma leitura em lote não tem pergunta (`Revisoes::Conclusao`).
  def perguntas(turnos)
    turnos.select { |turno| turno.pergunta.present? }.map { |turno| [lugar(turno), { role: 'user', content: turno.pergunta }] }
  end

  def turnos_na_tela
    todos = turnos.includes(:execucao).to_a
    fora = todos.select { |turno| acesso.esconde?(turno) }.map(&:pedido_id)
    todos.reject { |turno| fora.include?(turno.pedido_id) || fora.include?(turno.junto_de) }
  end

  # Uma ação de cada vez: a que espera a vez fica fora, e vai junto da que está à vista.
  def na_vez(visiveis)
    fila = ::Autonomia::Guide::FilaDeAcoes.new(visiveis)
    visiveis.reject { |turno| turno.trocada? || fila.espera_a_vez?(turno) }.map { |turno| turno.para_tela(proximas: fila.proximas(turno)) }
  end

  # O acesso de hoje de quem é dono da conversa.
  def acesso
    @acesso ||= ::Autonomia::Guide::AcessoDoTurno.new(account.account_users.find_by(user_id: user_id))
  end

  # O Guia que só disse por que não respondeu (`Registro#sem_resposta`) fica sem fala: resolvido o motivo, a frase faria o
  # modelo achar que a IA da conta continua sem crédito.
  def mensagens_de(turno)
    sem_resposta = turno.diagnostico.is_a?(Hash) && turno.diagnostico['sem_resposta'].present?
    return so_a_pergunta(turno) if sem_resposta
    return turno.mensagens if acesso.cabe?(turno)
    return acesso.recebe_aviso?(turno.aviso_id) ? turno.mensagens : [] if turno.aviso_id

    so_a_pergunta(turno)
  end

  def so_a_pergunta(turno) = turno.mensagens.select { |mensagem| mensagem[:role] == 'user' }
end
