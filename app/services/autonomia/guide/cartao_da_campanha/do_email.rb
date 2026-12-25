# A campanha de e-mail pronta: mandar agora, agendar, retomar, cancelar ou apagar. O corpo é uma página inteira: o cartão
# mostra o começo do texto.
class Autonomia::Guide::CartaoDaCampanha::DoEmail < Autonomia::Guide::CartaoDaCampanha::Leitura
  COMECO = 300
  # O que o cliente não lê, e o rodapé fixo de descadastro.
  FORA_DO_TEXTO = 'head, script, style, .footer-locked, a[href*="unsubscribe_url"], [style*="display:none"], [style*="display: none"]'.freeze
  EM_LINHA_PROPRIA = 'p, div, br, li, tr, td, h1, h2, h3, h4'.freeze
  # Os nomes curtos que o motor de e-mail aceita (`EmailCampaigns::TemplateRenderer`).
  CAMPOS_DO_EMAIL = { 'nome' => 'cliente.nome', 'primeiro_nome' => 'cliente.primeiro_nome', 'email' => 'cliente.email',
                      'contact.email' => 'cliente.email', 'empresa' => 'empresa_cliente.nome' }.freeze

  def existe? = campanha.present?
  def para_no_meio? = true
  def ja_marcada? = campanha.scheduled?
  def nome = campanha.name
  def assunto = legivel(campanha.subject.to_s)
  def outro_assunto = legivel(segunda_gravada(ligacao).to_h['subject'].to_s)
  def divisao = (como_dividiu(ligacao) if outro_assunto.present?)
  def titulo_da_mensagem = :comeco_do_email
  def contados = @valores.keys & %w[scheduled_at]

  # Quem falta receber. Antes do primeiro envio a lista é refeita pelo público salvo: conta como ela vai ficar.
  def para_quem
    faltam(contar { quantos_faltam }, ja_saiu: campanha.email_campaign_recipients.where.not(sent_at: nil).exists?)
  end

  # Um e-mail só com imagens não tem texto para mostrar, e pode sair.
  def incompleta? = manda? && (campanha.subject.blank? || campanha.body_html.blank?)

  def canal
    remetente = campanha.sender_address
    remetente ? "#{texto('canais.email')} (#{remetente})" : texto('canais.email')
  end

  # Agendar sem hora a plataforma recusa: a linha não aparece.
  def quando
    return agora unless @acao.end_with?('/schedule')

    quando_sai(hora) if hora
  rescue ArgumentError
    nil
  end

  def mensagem = legivel(texto_do_corpo).truncate(COMECO, separator: ' ', omission: '…')

  private

  def quantos_faltam
    total = campanha.email_campaign_recipients.pending.count
    return total unless envia?

    mudanca = ::CampaignJourney::EmailAudienceRecipients.new(campanha).preview
    [total + mudanca[:to_add] - mudanca[:to_remove], 0].max
  end

  def hora = (Time.zone.parse(@valores['scheduled_at'].to_s) if @acao.end_with?('/schedule') && @valores['scheduled_at'].present?)

  def campanha = (@campanha ||= ::EmailCampaign.find_by(account_id: @account.id, id: @id))
  def ligacao = (@ligacao ||= ::CampaignAudienceLink.for_campaign(campanha))
  def colunas = (@colunas ||= ::CampaignJourney::AudienceColumns.key_map(ligacao&.campaign_import))

  def texto_do_corpo
    pagina = Nokogiri::HTML5(campanha.body_html.to_s)
    pagina.css(FORA_DO_TEXTO).remove
    pagina.xpath('//text()').each { |trecho| trecho.content = trecho.content.tr("\r\n\t", ' ') }
    pagina.css(EM_LINHA_PROPRIA).each { |bloco| bloco.add_next_sibling(Nokogiri::XML::Text.new("\n", pagina)) }
    pagina.text.lines.map(&:squish).compact_blank.join("\n")
  end

  def entre_colchetes(campo)
    super(CAMPOS_DO_EMAIL.fetch(campo.split('|').first.to_s.strip, campo))
  end

  # O e-mail aceita qualquer coluna da planilha, e ela aparece pelo nome dela.
  def desconhecido(campo) = "[#{colunas[campo] || campo.tr('_', ' ').capitalize}]"
end
