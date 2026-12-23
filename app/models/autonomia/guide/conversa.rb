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
    recentes = do_historico(turnos.where.not(::Autonomia::Guide::AvisosNoHistorico::E_AVISO)).limit(limite).reverse
    ditas = falas(recentes, exceto).last(limite)
    (ditas + avisos(recentes, ditas)).sort_by(&:first).map(&:last)
  end

  def resumo
    { 'id' => id, 'titulo' => titulo, 'atualizada_em' => updated_at.iso8601 }
  end

  # O painel segue o acesso de hoje: o turno respondido com um acesso perdido não aparece. O turno sem marca, de antes
  # dela existir, continua na tela.
  def para_tela
    { 'id' => id, 'titulo' => titulo, 'atualizada_em' => updated_at.iso8601,
      'turnos' => turnos_na_tela.map(&:para_tela) }
  end

  private

  # Do mais novo para o mais antigo, só com o que o histórico lê.
  def do_historico(escopo)
    escopo.reorder(created_at: :desc, id: :desc)
          .select(:id, :pedido_id, :pergunta, :resposta, :diagnostico, :status, :created_at)
  end

  def falas(recentes, exceto)
    pais = recentes.reject(&:junto_de).map(&:pedido_id)
    juntas = recentes.select(&:junto_de).group_by(&:junto_de)
    recentes.flat_map { |turno| no_lugar(turno, mensagens_no_historico(turno, pais, juntas, exceto)) }
  end

  # O aviso de uma pergunta que já saiu pelo limite sai com ela.
  def avisos(recentes, ditas)
    a_vista = recentes.drop_while { |turno| ditas.any? && turno.id != ditas.first.first[1] }
    escolhidos = ::Autonomia::Guide::AvisosNoHistorico.new(turnos).escolher(a_vista)
    do_historico(turnos.where(id: escolhidos)).flat_map { |turno| no_lugar(turno, mensagens_de(turno)) }
  end

  # Cada mensagem com o lugar dela na conversa, para o aviso entrar onde apareceu.
  def no_lugar(turno, mensagens)
    mensagens.each_with_index.map { |mensagem, ordem| [[turno.created_at, turno.id, ordem], mensagem] }
  end

  def mensagens_no_historico(turno, pais, juntas, exceto)
    pai = turno.junto_de
    return [] if exceto.present? && [turno.pedido_id, pai].include?(exceto)
    return [] if pai && pais.include?(pai)
    return [{ role: 'user', content: turno.pergunta }] if pai

    com_juntas(turno, juntas[turno.pedido_id])
  end

  def com_juntas(turno, juntas)
    return mensagens_de(turno) if juntas.blank? || turno.aviso_id

    falas = (juntas + [turno]).sort_by { |t| [t.created_at, t.id] }.map { |t| { role: 'user', content: t.pergunta } }
    falas + mensagens_de(turno).drop(1)
  end

  def turnos_na_tela
    todos = turnos.includes(:execucao).to_a
    fora = todos.select { |turno| acesso.esconde?(turno) }.map(&:pedido_id)
    todos.reject { |turno| fora.include?(turno.pedido_id) || fora.include?(turno.junto_de) }
  end

  # O acesso de hoje de quem é dono da conversa.
  def acesso
    @acesso ||= ::Autonomia::Guide::AcessoDoTurno.new(account.account_users.find_by(user_id: user_id))
  end

  # O Guia que só disse por que não respondeu (`Registro#sem_resposta`) fica sem fala: resolvido o motivo, a frase faria o
  # modelo achar que a IA da conta continua sem crédito.
  def mensagens_de(turno)
    sem_resposta = turno.diagnostico.is_a?(Hash) && turno.diagnostico['sem_resposta'].present?
    return turno.mensagens.first(1) if sem_resposta
    return turno.mensagens if acesso.cabe?(turno)
    return acesso.recebe_aviso?(turno.aviso_id) ? turno.mensagens : [] if turno.aviso_id

    turno.mensagens.first(1)
  end
end
