# Os parâmetros do modelo aprovado (template) que o MessageSender manda fora da janela de conversa. Separado do
# MessageSender só para a classe caber no limite de tamanho; lê o mesmo `metadata` do follow-up.
module Crm::FollowUps::TemplateParams
  private

  # A chave `namespace` é OMITIDA quando não há valor, em vez de ir como nil. O TEMPLATE_PARAMS_SCHEMA
  # do Message declara namespace como 'string' e exige só 'name'; mandar nil reprova a validação com
  # "Template params/namespace must be of type string" e derruba o envio inteiro. Namespace só existe
  # na API on-premise do WhatsApp — nada no follow-up preenche `template_namespace`, então ele nunca
  # era string e TODO envio por template morria aqui (104 falhas numa conta de produção entre 07 e
  # 08/2026, com o template certo já escolhido pela IA).
  def native_template_params
    params = {
      name: metadata['template_name'].to_s.strip,
      language: metadata['template_language'].to_s.strip,
      processed_params: template_variables
    }
    namespace = metadata['template_namespace'].to_s.strip
    params = params.merge(namespace: namespace) if namespace.present?
    # #1498: o modelo escolhido pelo Garantir vai com a categoria, como o contrato do upstream pede.
    category = metadata['template_params_category'].to_s.strip
    category.present? ? params.merge(category: category) : params
  end

  # Slot values composed by the AI follow-up composer (keys "1", "2", …). On the
  # native WhatsApp path these become the template's positional processed_params;
  # on the Channel::Api path they feed TemplateRenderer's named-variable lookup
  # (TemplateRenderer still ignores anything it does not support). Returns {} for
  # plain auto-send follow-ups that carry no template variables.
  def template_variables
    metadata['template_processed_params'].presence.to_h
  end
end
