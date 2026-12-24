# A mensagem como o cliente lê: o que muda de pessoa para pessoa aparece entre colchetes, e não como código.
module Autonomia::Guide::CartaoDaCampanha::TextoDoCliente
  # Os campos do cliente no texto da mensagem e nas variáveis do modelo, pelo nome que o catálogo da plataforma já dá.
  CAMPOS_DO_CLIENTE = { 'contact.name' => 'cliente.nome', 'contact.first_name' => 'cliente.primeiro_nome',
                        'contact.company' => 'empresa_cliente.nome' }.freeze

  private

  def legivel(mensagem, valores = {})
    preenchida = ::CampaignJourney::TemplatePlaceholders.render(mensagem, valores)
    campos = ::CampaignJourney::TemplatePlaceholders.keys(preenchida).index_with { |campo| entre_colchetes(campo) }
    ::CampaignJourney::TemplatePlaceholders.render(preenchida, campos)
  end

  # "[Primeiro nome do cliente]" ou, na coluna do público, "[Vencimento]". `{{ contact.name | upcase }}` é o mesmo campo.
  def entre_colchetes(campo)
    campo = campo.split('|').first.to_s.strip
    catalogo = ::TemplateFields::Catalog
    return "[#{catalogo.audience_column(campo)}]" if catalogo.audience_key?(campo)

    chave = CAMPOS_DO_CLIENTE.fetch(campo, campo)
    catalogo.known?(chave) ? "[#{catalogo.label(chave)}]" : desconhecido(campo)
  end

  # `contact.cidade` é um dado que o envio preenche; `1`, sem valor, é uma variável do modelo que ficou sem preencher.
  def desconhecido(campo)
    nome = campo.split('.').last if campo.include?('.')
    nome.present? ? "[#{nome.tr('_', ' ').capitalize}]" : texto('falta_preencher')
  end

  # O pedido vem do modelo de IA: o que não for um conjunto de campos vale como vazio.
  def campos(valor) = valor.is_a?(Hash) ? valor.with_indifferent_access : {}.with_indifferent_access
  def preenchidos(valor) = campos(valor).select { |_, item| item.is_a?(String) || item.is_a?(Numeric) }.compact_blank

  def inteiro(valor) = Integer(valor.to_s, 10, exception: false)

  # As variáveis de quem sai para um público salvo: valem estas, e não as do modelo, como no envio.
  def do_publico(ligacoes, padroes)
    preenchidos(padroes).merge(campos(ligacoes).transform_values { |ligacao| da_ligacao(campos(ligacao)) }.compact)
  end

  def da_ligacao(ligacao)
    valor = ligacao['value'].to_s
    case ligacao['source']
    when 'fixed' then valor.squish.presence
    when 'column' then "[#{valor}]"
    when 'contact' then entre_colchetes("contact.#{valor}")
    when 'field' then entre_colchetes(valor)
    end
  end

  # No WhatsApp Oficial quem sai é o modelo aprovado, e não o texto do campo mensagem.
  def do_modelo(caixa, parametros, do_publico = {})
    parametros = campos(parametros)
    modelo = modelo_da(caixa, parametros)
    return if modelo.nil?

    do_topo = preenchidos(campos(parametros[:processed_params])[:header]).merge(so_do_topo(do_publico))
    do_corpo = preenchidos(::CampaignJourney::TemplatePlaceholders.body_values(parametros[:processed_params])).merge(do_publico)
    partes_do_modelo(modelo, do_topo, do_corpo).compact_blank.join("\n").presence
  end

  def modelo_da(caixa, parametros)
    Array(caixa&.channel.try(:message_templates)).find do |um|
      um['name'] == parametros['name'] && um['language'].to_s.casecmp?(parametros['language'].to_s)
    end
  end

  # A foto, o cupom, a validade ou os cartões que o modelo pede e não vieram: a conferência é a da própria plataforma.
  def falta_no_modelo?(caixa, modelo, parametros)
    parametros = parametros.merge(processed_params: campos(parametros[:processed_params]))
    ::CampaignJourney::WhatsappCampaignCreator.normalized_template_params(parametros, template: modelo, inbox: caixa)
    false
  rescue ::Whatsapp::Templates::HeaderMedia::Invalid
    true
  end

  # Na ordem em que chegam no WhatsApp do cliente.
  def partes_do_modelo(modelo, do_topo, do_corpo)
    [topo_do_modelo(parte(modelo, 'HEADER'), do_topo), parte(modelo, 'LIMITED_TIME_OFFER')&.dig('limited_time_offer', 'text'),
     legivel(parte(modelo, 'BODY')&.dig('text').to_s, do_corpo), parte(modelo, 'FOOTER')&.dig('text'),
     botoes_do_modelo(modelo), cartoes_do_modelo(modelo)]
  end

  def parte(modelo, tipo) = ::CampaignJourney::TemplateVariableKeys.component(modelo, tipo)

  def topo_do_modelo(topo, valores)
    return if topo.nil? || topo['format'].blank?

    formato = topo['format'].to_s.downcase
    formato == 'text' ? legivel(topo['text'].to_s, valores) : texto("topo.#{formato}", default: '')
  end

  def botoes_do_modelo(modelo)
    nomes = Array(parte(modelo, 'BUTTONS')&.dig('buttons')).filter_map { |botao| botao['text'].presence }
    texto('botoes', count: nomes.size, nomes: nomes.join(', ')) if nomes.any?
  end

  # A posição de cada botão de link com variável.
  def botoes_com_variavel(modelo)
    chaves = ::CampaignJourney::TemplateVariableKeys
    chaves.button_keys(modelo).map { |chave| inteiro(chave.delete_prefix(chaves::BUTTON_PREFIX)) }
  end

  def cartoes_do_modelo(modelo)
    cartoes = Array(parte(modelo, 'CAROUSEL')&.dig('cards'))
    texto('cartoes', count: cartoes.size) if cartoes.any?
  end

  def so_do_topo(valores)
    prefixo = ::CampaignJourney::TemplateVariableKeys::HEADER_PREFIX
    valores.select { |chave, _| chave.start_with?(prefixo) }.transform_keys { |chave| chave.delete_prefix(prefixo) }
  end
end
