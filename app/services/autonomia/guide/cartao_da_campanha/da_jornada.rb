# A campanha que sai para um público salvo (`campaign_journey`). A de e-mail nasce rascunho e não manda nada.
class Autonomia::Guide::CartaoDaCampanha::DaJornada < Autonomia::Guide::CartaoDaCampanha::Leitura
  CAMPOS = %w[title channel inbox_id campaign_import_id scheduled_at message message_body template_params subject draft_id
              variable_bindings variable_defaults free_text duas_versoes].freeze
  CANAIS = { 'whatsapp_cloud' => 'whatsapp', 'whatsapp_api' => 'whatsapp_api', 'sms' => 'sms', 'email' => 'email' }.freeze

  def pede_publico? = true
  def publico_antes_da_mensagem? = true
  def falta_a_caixa? = !email? && (canal_da(caixa).nil? || canal_da(caixa) != @valores['channel'])
  def para_no_meio? = @valores['channel'] == 'whatsapp_api'
  def nome = @valores['title']
  def contados = @valores.keys & CAMPOS
  def assunto = (@valores['subject'] if email?)

  def canal
    tipo = CANAIS[@valores['channel']]
    return if tipo.nil?

    caixa_e_canal(caixa, tipo) || texto("canais.#{tipo}")
  end

  # O público que ainda está sendo salvo não tem conta.
  def para_quem = pelo_publico(publico, (::Autonomia::Guide::CartaoDaCampanha::CaixaDoPedido::NO_PUBLICO[@valores['channel']] if pronto?))

  def sai? = !email?
  def volta = email? ? texto('volta.rascunho') : super

  def quando
    email? ? texto('rascunho') : quando_sai(hora)
  rescue ArgumentError
    nil
  end

  def mensagem
    return if email?

    do_modelo(caixa, @valores['template_params'], variaveis) || legivel(texto_da_mensagem)
  end

  def segunda
    da_segunda(caixa, campos(@valores['duas_versoes'])[:segunda], parametros: @valores['template_params'], variaveis: variaveis) unless email?
  end

  def divisao = como_divide(@valores['duas_versoes'], sorteados)

  # Só o WhatsApp Oficial tem a mensagem de quem conversou nas últimas 24 horas.
  def texto_livre = (legivel(@valores['free_text'].to_s) if oficial?)

  # O envio pede um modelo aprovado e cada variável dele ligada a um dado do público ou com um texto padrão; o que vier
  # preenchido no modelo não conta.
  def incompleta? = super || (oficial? && (!aprovado? || falta_variavel? || falta_no_modelo?(caixa, modelo, do_pedido)))

  private

  def texto_da_mensagem = (@valores['message_body'].presence || @valores['message']).to_s
  def pronto? = ::CampaignJourney::AudienceCampaignCreator::READY_STATUSES.include?(publico&.status)
  def oficial? = @valores['channel'] == 'whatsapp_cloud'
  def do_pedido = campos(@valores['template_params'])
  def modelo = modelo_da(caixa, do_pedido)
  def aprovado? = modelo.to_h['status'].to_s.casecmp?('approved')
  def falta_variavel? = (::CampaignJourney::TemplateVariableKeys.keys(modelo) - variaveis.keys).any?

  def hora = (Time.zone.parse(@valores['scheduled_at'].to_s) if @valores['scheduled_at'].present? && !email?)

  def publico = (@publico ||= @account.campaign_imports.campaign_flows.find_by(id: @valores['campaign_import_id']))

  # Quem entra no sorteio das versões, pela conta do próprio envio (`CampaignJourney::Medicao`), já sem o grupo que não recebe.
  def sorteados
    return unless publico && CANAIS.key?(@valores['channel'])

    recebem = contar { previa.receive_ids.size }
    recebem - (recebem * inteiro(@valores['grupo_de_controle_pct']).to_i / 100) if recebem
  end

  def previa
    ::CampaignJourney::RecipientPreview.new(
      publico, channel: @valores['channel'], message_body: texto_da_mensagem,
               variable_bindings: campos(@valores['variable_bindings']).select { |_, ligacao| ligacao.is_a?(Hash) },
               variable_defaults: preenchidos(@valores['variable_defaults'])
    )
  end

  def variaveis = do_publico(@valores['variable_bindings'], @valores['variable_defaults'])

  def email? = @valores['channel'] == 'email'
  def caixa = (@caixa ||= @account.inboxes.find_by(id: @valores['inbox_id']))
end
