# Para quem vai, ou em que página do site aparece, e o que o cliente lê.
class Autonomia::Guide::CartaoDaCampanha::Conteudo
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

    preenchido = campos_de(escolhido['processed_params'])
    [escolhido['name'], escolhido['language'].to_s.downcase, (na_jornada? ? so_do_modelo(preenchido) : preenchido).compact_blank]
  end

  # Na jornada, as variáveis substituem o que veio preenchido no texto, no topo e nos links
  # (`CampaignJourney::TemplateVariableKeys.apply`). O resto é do modelo: o cupom, a foto, a validade.
  def so_do_modelo(preenchido)
    topo = campos_de(preenchido['header']).reject { |campo, _| variaveis.key?("header.#{campo}") }
    botoes = Array.wrap(preenchido['buttons']).each_with_index.reject { |_, lugar| variaveis.key?("button.#{lugar}") }
    preenchido.except('body').merge('header' => topo, 'buttons' => botoes)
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
