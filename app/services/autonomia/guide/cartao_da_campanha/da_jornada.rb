# A campanha que sai para um público salvo (`campaign_journey`). A de e-mail nasce rascunho e não manda nada.
class Autonomia::Guide::CartaoDaCampanha::DaJornada < Autonomia::Guide::CartaoDaCampanha::Leitura
  CAMPOS = %w[title channel inbox_id campaign_import_id scheduled_at message message_body template_params subject draft_id
              variable_bindings variable_defaults free_text duas_versoes].freeze
  CANAIS = { 'whatsapp_cloud' => 'whatsapp', 'whatsapp_api' => 'whatsapp_api', 'sms' => 'sms', 'email' => 'email' }.freeze
  NO_PUBLICO = { 'whatsapp_cloud' => 'whatsapp', 'whatsapp_api' => 'whatsapp', 'sms' => 'sms', 'email' => 'email' }.freeze

  def pede_publico? = true
  def nome = @valores['title']
  def contados = @valores.keys & CAMPOS
  def assunto = (@valores['subject'] if email?)

  def canal
    tipo = CANAIS[@valores['channel']]
    return if tipo.nil?

    caixa_e_canal(caixa, tipo) || texto("canais.#{tipo}")
  end

  def para_quem = pelo_publico(publico, NO_PUBLICO[@valores['channel']])

  def quando
    return texto('rascunho') if email?

    quando_sai(@valores['scheduled_at'].presence && Time.zone.parse(@valores['scheduled_at'].to_s))
  rescue ArgumentError
    nil
  end

  def mensagem
    return if email?

    do_modelo(caixa, @valores['template_params'], variaveis) || legivel((@valores['message_body'] || @valores['message']).to_s)
  end

  def segunda
    da_segunda(caixa, campos(@valores['duas_versoes'])[:segunda], parametros: @valores['template_params'], variaveis: variaveis) unless email?
  end

  # O sorteio das versões tira antes o grupo que não recebe.
  def divisao
    total = publico&.channels.to_h.dig(NO_PUBLICO[@valores['channel']], 'count')
    total -= total * inteiro(@valores['grupo_de_controle_pct']).to_i / 100 if total
    como_divide(@valores['duas_versoes'], total)
  end

  def texto_livre = (legivel(@valores['free_text'].to_s) unless email?)

  private

  def publico = (@publico ||= @account.campaign_imports.campaign_flows.find_by(id: @valores['campaign_import_id']))
  def variaveis = do_publico(@valores['variable_bindings'], @valores['variable_defaults'])

  def email? = @valores['channel'] == 'email'
  def caixa = (@caixa ||= @account.inboxes.find_by(id: @valores['inbox_id']))
end
