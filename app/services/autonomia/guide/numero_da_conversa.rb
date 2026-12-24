# A conversa tem dois números: o da tela (`display_id`), que as rotas dela pedem, e o do banco, que o CRM usa (#4082).
# Para o Guia existe um só, o que aparece na tela: toda leitura chega com ele, e o pedido que o CRM espera com o do banco
# sai trocado. Quem usa são as duas portas do Guia, `Consulta` e `Acoes`.
class Autonomia::Guide::NumeroDaConversa
  # Onde `conversation_id` é o do banco. No resto da API ele já é o da tela.
  NA_LEITURA = %w[crm/cards crm/kanban crm/follow_ups crm/conversations crm/calendar crm/ai_suggestions crm/meta_ads_connection
                  autonomia/decisores autonomia/agents/message_reports captain/message_reports whatsapp_calls reporting_events].freeze
  # Embaixo de outro registro: `conversations/:id/reporting_events`, `autonomia/agents/:agent_id/faq_suggestions`.
  EMBAIXO = %w[/reporting_events /faq_suggestions].freeze
  # A ligação que começa devolve o da tela; a que se lê, o do banco.
  JA_DA_TELA = 'whatsapp_calls/initiate'.freeze
  NO_PEDIDO = %w[crm/cards crm/follow_ups autonomia/decisores].freeze
  CAMPOS = %w[conversation_id conversation_ids].freeze
  # A conversa dentro de outro registro vem com os dois números, em qualquer rota.
  DENTRO_DE_OUTRO = %w[conversation linked_conversations source_conversation].freeze
  DA_TELA = 'display_id'.freeze

  def initialize(account)
    @account = account
  end

  # O corpo da resposta, em texto, com o número da tela.
  def na_leitura(caminho, corpo)
    do_banco = do_banco?(caminho, NA_LEITURA)
    return corpo unless do_banco || corpo.to_s.include?(%("#{DA_TELA}"))

    dados = JSON.parse(corpo.to_s)
    JSON.generate(andar(dados, (da_tela_por_banco(numeros_em(dados)) if do_banco)))
  rescue JSON::ParserError
    corpo
  end

  # O corpo ou os filtros do pedido, com o número que a plataforma espera.
  def no_pedido(caminho, dados)
    do_banco?(caminho, NO_PEDIDO) ? andar(dados, do_banco_por_tela(numeros_em(dados))) : dados
  end

  private

  def do_banco?(caminho, rotas)
    recurso = caminho.to_s.delete_prefix(::Autonomia::Guide::Rotas.caminho(@account.id, ['']))
    return false if recurso == JA_DA_TELA

    EMBAIXO.any? { |parte| recurso.include?(parte) } || rotas.any? { |rota| recurso == rota || recurso.start_with?("#{rota}/") }
  end

  def numeros_em(dados)
    case dados
    when Hash then dados.flat_map { |chave, valor| CAMPOS.include?(chave.to_s) ? Array(valor) : numeros_em(valor) }.compact
    when Array then dados.flat_map { |item| numeros_em(item) }
    else []
    end
  end

  # A conversa apagada fica sem número.
  def da_tela_por_banco(numeros)
    achados = @account.conversations.where(id: numeros).pluck(:id, :display_id).to_h.transform_keys(&:to_s)
    numeros.to_h { |numero| [numero.to_s, achados[numero.to_s]] }
  end

  # No pedido, o número da tela sem conversa vai como um que não existe.
  NENHUMA = 0

  def do_banco_por_tela(numeros)
    achados = @account.conversations.where(display_id: numeros).pluck(:display_id, :id).to_h.transform_keys(&:to_s)
    numeros.to_h { |numero| [numero.to_s, numero.present? ? achados.fetch(numero.to_s, NENHUMA) : numero] }
  end

  # `mapa`: o que está escrito => o que fica; nil quando a rota já fala o número da tela.
  def andar(dados, mapa)
    case dados
    when Hash then dados.to_h { |chave, valor| [chave, no_campo(chave.to_s, valor, mapa)] }
    when Array then dados.map { |item| andar(item, mapa) }
    else dados
    end
  end

  def no_campo(chave, valor, mapa)
    return na_troca(valor, mapa) if CAMPOS.include?(chave)

    andado = andar(valor, mapa)
    return andado unless DENTRO_DE_OUTRO.include?(chave)

    andado.is_a?(Array) ? andado.map { |conversa| com_o_da_tela(conversa) } : com_o_da_tela(andado)
  end

  def na_troca(valor, mapa)
    return valor if mapa.nil?

    valor.is_a?(Array) ? valor.map { |item| mapa.fetch(item.to_s, item) } : mapa.fetch(valor.to_s, valor)
  end

  def com_o_da_tela(conversa)
    conversa.is_a?(Hash) && conversa[DA_TELA] ? conversa.merge('id' => conversa[DA_TELA]) : conversa
  end
end
