# Para quem vai, ou em que página do site aparece, e o que o cliente lê.
class Autonomia::Guide::CartaoDaCampanha::Conteudo
  PARTES = (%w[body header footer buttons] + ::Whatsapp::Templates::ForkParamKeys::KEYS).freeze

  def initialize(acao, campos)
    @acao = acao
    @campos = campos
  end

  # nil sem mensagem: ainda não há o que comparar.
  def resumo
    mensagem = modelo || texto
    Digest::SHA256.hexdigest(em_ordem([publico, pagina, mensagem, variaveis]).to_json) if mensagem
  end

  private

  def publico
    etiquetas = ::Autonomia::Guide::CartaoDaCampanha::Publico.em_lista(@campos['audience'])
    [etiquetas.map { |item| item.values_at(:type, :id).map(&:to_s) }.uniq.sort, @acao.dig('dados', 'corpo', 'campaign_import_id').to_s]
  end

  def pagina = (@campos['trigger_rules']['url'] if @campos['trigger_rules'].is_a?(Hash))

  # Com um modelo salvo, o cliente lê o modelo com o que o preenche; o texto que veio junto é só do Guia.
  def modelo
    return @campos['template_id'].to_s if @campos['template_id'].present?

    escolhido = @campos['template_params']
    return unless escolhido.is_a?(Hash) && escolhido['name'].present?

    preenchido = em_partes(escolhido['processed_params'])
    preenchido = so_do_modelo(preenchido) if na_jornada?
    [escolhido['name'], escolhido['language'].to_s.downcase, preenchido.merge('buttons' => botoes(preenchido)).compact_blank]
  end

  # O envio também aceita só os valores do texto, soltos ou em lista (`Whatsapp::TemplateParameterConverterService`).
  def em_partes(preenchido)
    return preenchido if preenchido.is_a?(Hash) && preenchido.keys.intersect?(PARTES)

    { 'body' => ::CampaignJourney::TemplatePlaceholders.body_values(preenchido).transform_values(&:to_s) }
  end

  # Cada botão que leva um valor, e a posição dele: o que não leva é igual para todos, venha ou não no pedido.
  def botoes(preenchido)
    parado = ::CampaignJourney::TemplateVariableKeys::STATIC_BUTTON
    todos = Array.wrap(preenchido['buttons']).each_with_index.reject { |botao, _| campos_de(botao).blank? || botao == parado }
    na_jornada? ? todos.reject { |_, lugar| variaveis.key?("button.#{lugar}") } : todos
  end

  # Na jornada, as variáveis substituem o que veio preenchido no texto, no topo e nos links
  # (`CampaignJourney::TemplateVariableKeys.apply`). O resto é do modelo: o cupom, a foto, a validade.
  def so_do_modelo(preenchido)
    topo = campos_de(preenchido['header']).reject { |campo, _| variaveis.key?("header.#{campo}") }
    preenchido.except('body').merge('header' => topo)
  end

  # O valor de cada variável da jornada, do mesmo jeito venha ele como texto fixo ou como padrão. Ligada a um dado da pessoa,
  # conta o dado; o padrão é só para quem não o tem.
  def variaveis
    return {} unless na_jornada?

    @variaveis ||= begin
      padroes = campos_de(@campos['variable_defaults']).transform_values { |padrao| padrao.to_s.squish }
      ligadas = campos_de(@campos['variable_bindings']).transform_values { |ligacao| dado(campos_de(ligacao)) }
      padroes.merge(ligadas.compact_blank).compact_blank
    end
  end

  def dado(ligacao)
    valor = ligacao['value'].to_s
    case ligacao['source']
    when 'fixed' then valor.squish
    when 'contact' then ['field', ::CampaignJourney::VariableBindings::CONTACT_FIELDS[valor]]
    when 'column' then ['field', "#{::TemplateFields::Catalog::AUDIENCE_PREFIX}#{valor}"]
    else [ligacao['source'], valor]
    end
  end

  def campos_de(valor) = valor.is_a?(Hash) ? valor : {}

  def texto = (@campos['message_body'].presence || @campos['message']).to_s.strip.presence

  def na_jornada? = @acao['nome'] == ::Autonomia::Guide::CartaoDaCampanha::CaixaDoPedido::JORNADA

  # O banco guarda os campos em outra ordem: o resumo não pode mudar por isso.
  def em_ordem(valor)
    case valor
    when Hash then valor.map { |campo, dentro| [campo.to_s, em_ordem(dentro)] }.sort_by(&:first)
    when Array then valor.map { |dentro| em_ordem(dentro) }
    else valor
    end
  end
end
