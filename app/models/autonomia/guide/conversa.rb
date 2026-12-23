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

  def self.do_turno(turno_id, account:, user:)
    return if turno_id.nil?

    de(account, user).find_by(id: ::Autonomia::Guide::Turno.where(id: turno_id).select(:conversation_id))
  end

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
  # Começa depois do que já está resumido (`ResumoDaConversa`). O teto só pega quando o resumo está atrasado.
  def historico(exceto: nil)
    recentes = turnos.where('id > ?', resumo_do_comeco.ate).reorder(created_at: :desc, id: :desc)
                     .limit(::Autonomia::Guide::Chat::MAX_HISTORY / 2)
    mensagens_em_ordem(recentes, exceto)
  end

  # As mensagens destes turnos, com as mesmas regras do histórico: é o que o resumo lê.
  def mensagens_dos_turnos(ids)
    mensagens_em_ordem(turnos.where(id: ids).reorder(created_at: :desc, id: :desc))
  end

  def resumo_do_comeco = @resumo_do_comeco ||= ::Autonomia::Guide::ResumoDaConversa.new(self)

  # O acesso de hoje de quem é dono da conversa.
  def acesso
    @acesso ||= ::Autonomia::Guide::AcessoDoTurno.new(account.account_users.find_by(user_id: user_id))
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

  # `do_mais_novo`: a consulta dos turnos, do mais novo para o mais antigo.
  def mensagens_em_ordem(do_mais_novo, exceto = nil)
    lidos = do_mais_novo.select(:id, :pedido_id, :pergunta, :resposta, :diagnostico, :status, :created_at).reverse
    pais = lidos.reject(&:junto_de).map(&:pedido_id)
    juntas = lidos.select(&:junto_de).group_by(&:junto_de)
    lidos.flat_map { |turno| mensagens_no_historico(turno, pais, juntas, exceto) }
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
    fora = todos.reject { |turno| acesso.sem_marca?(turno) || acesso.cabe?(turno) }.map(&:pedido_id)
    todos.reject { |turno| fora.include?(turno.pedido_id) || fora.include?(turno.junto_de) }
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
