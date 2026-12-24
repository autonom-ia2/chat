# Em que cliente uma ação do Guia toca (#4083): o contato, a conversa ou o card que ela cria, move ou agenda.
#
# Quando o processo cai entre a ação e a anotação dela, é isto que diz se repetir pode chegar duas vezes ao cliente. Só o
# POST conta: alterar de novo com os mesmos dados não manda nada. nil quando a ação não alcança cliente nenhum (criar uma
# etiqueta, um funil): essa o modelo confere e refaz.
module Autonomia::Guide::AlvoDoPasso
  ASSUNTOS = %w[conversations contacts crm/cards crm/follow_ups crm/meetings relacionamentos].freeze
  CLIENTES = %w[contact_id contact_ids conversation_id conversation_ids card_id card_ids pessoa_id].freeze

  module_function

  # -> { 'card_id' => ['7'] }, no formato em que volta do banco.
  def de(acao, dados)
    verbo, rota = acao.to_s.split(' ', 2)
    return unless verbo == 'POST'

    ids = no_corpo(dados[:corpo]).merge(no_corpo(dados[:caminho]))
    ids = ids.merge(dados[:caminho].to_h.stringify_keys) if do_cliente?(rota)
    ids.transform_values { |valor| Array(valor).map(&:to_s).compact_blank.sort }.compact_blank.presence
  end

  def do_cliente?(rota) = ASSUNTOS.any? { |assunto| rota == assunto || rota.to_s.start_with?("#{assunto}/") }

  def no_corpo(valor)
    case valor
    when Hash
      valor.reduce({}) { |ids, (chave, dentro)| ids.merge(CLIENTES.include?(chave.to_s) ? { chave.to_s => dentro } : no_corpo(dentro)) }
    when Array then valor.map { |item| no_corpo(item) }.reduce({}, :merge)
    else {}
    end
  end
end
