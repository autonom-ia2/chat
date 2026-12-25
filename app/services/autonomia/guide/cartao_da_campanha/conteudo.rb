# Para quem vai, ou em que página do site aparece, e o que o cliente lê.
class Autonomia::Guide::CartaoDaCampanha::Conteudo
  def initialize(acao, campos)
    @acao = acao
    @campos = campos
  end

  # nil sem mensagem: ainda não há o que comparar.
  def resumo
    mensagem = modelo || texto
    Digest::SHA256.hexdigest(em_ordem([publico, @acao.dig('dados', 'corpo', 'campaign_import_id').to_s, pagina, mensagem]).to_json) if mensagem
  end

  private

  def publico
    ::Autonomia::Guide::CartaoDaCampanha::Publico.em_lista(@campos['audience']).map { |item| item.values_at(:type, :id).map(&:to_s) }.uniq.sort
  end

  def pagina = (@campos['trigger_rules']['url'] if @campos['trigger_rules'].is_a?(Hash))

  # Com um modelo salvo, o cliente lê o modelo com o que o preenche; o texto que veio junto é só do Guia. Na jornada, o que vem
  # preenchido no modelo não conta, como no envio (`DaJornada`).
  def modelo
    return @campos['template_id'].to_s if @campos['template_id'].present?

    escolhido = @campos['template_params']
    return unless escolhido.is_a?(Hash) && escolhido['name'].present?

    preenchido = na_jornada? ? @campos.values_at('variable_bindings', 'variable_defaults') : [escolhido['processed_params']]
    [escolhido['name'], escolhido['language'].to_s.downcase, *preenchido.map(&:presence)]
  end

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
