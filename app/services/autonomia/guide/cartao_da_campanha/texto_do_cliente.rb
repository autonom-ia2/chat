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
    campo.include?('.') ? "[#{campo.split('.').last.tr('_', ' ').capitalize}]" : texto('falta_preencher')
  end

  # O pedido vem do modelo de IA: o que não for um conjunto de campos vale como vazio.
  def campos(valor) = valor.is_a?(Hash) ? valor.with_indifferent_access : {}.with_indifferent_access
  def preenchidos(valor) = campos(valor).select { |_, item| item.is_a?(String) || item.is_a?(Numeric) }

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
    modelo = Array(caixa&.channel.try(:message_templates)).find do |um|
      um['name'] == parametros[:name] && um['language'].to_s.casecmp?(parametros[:language].to_s)
    end
    return if modelo.nil?

    processados = campos(parametros[:processed_params])
    partes_do_modelo(modelo, preenchidos(processados[:header]).merge(so_do_topo(do_publico)), do_corpo(processados).merge(do_publico))
      .compact_blank.join("\n").presence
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

  def cartoes_do_modelo(modelo)
    cartoes = Array(parte(modelo, 'CAROUSEL')&.dig('cards'))
    texto('cartoes', count: cartoes.size) if cartoes.any?
  end

  # O formato novo separa o corpo (`body`); o antigo manda as variáveis soltas.
  def do_corpo(processados) = preenchidos(processados[:body].is_a?(Hash) ? processados[:body] : processados)

  def so_do_topo(valores)
    prefixo = ::CampaignJourney::TemplateVariableKeys::HEADER_PREFIX
    valores.select { |chave, _| chave.start_with?(prefixo) }.transform_keys { |chave| chave.delete_prefix(prefixo) }
  end

  # A segunda versão da mensagem (#3099): outro modelo aprovado com as mesmas variáveis, ou outro texto.
  def da_segunda(caixa, dados, parametros: nil, variaveis: {})
    dados = campos(dados)
    return legivel(dados[:message_body].to_s).presence if dados[:template_name].blank?

    do_modelo(caixa, campos(parametros).merge(name: dados[:template_name], language: dados[:template_language]), variaveis)
  end

  def segunda_gravada(ligacao)
    versoes = ::CampaignJourney::DuasVersoes.new(ligacao)
    versoes.segunda if versoes.ativo?
  end

  # Com pouca gente cada pessoa recebe uma das duas; com muita, uma parte testa e as outras recebem a vencedora.
  def como_divide(regra, total)
    regra = campos(regra)
    motor = ::CampaignJourney::DuasVersoes
    divisao = motor::DIVISOES.find { |parte| parte == regra[:divisao].to_i } || motor::DIVISOES.first
    return texto('versoes.todos') if total && motor.plano(total, divisao)[:modo] == 'todos'

    texto("versoes.#{motor::CRITERIOS.find { |criterio| criterio == regra[:criterio] } || motor::CRITERIOS.first}")
  end

  def como_dividiu(ligacao, total)
    return texto('versoes.todos') if ligacao.teste_estado == 'todos'

    como_divide({ criterio: ligacao.teste_criterio, divisao: ligacao.teste_divisao }, total)
  end
end
