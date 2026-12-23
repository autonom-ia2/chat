# O cartão de confirmação da campanha (#4085): um item por linha, na ordem em que a pessoa confere antes de mandar para
# muita gente: nome, canal, para quem, quando e a mensagem que o cliente lê. Sem isto o cartão dizia só o nome e
# "e mais 2 ajustes", e na campanha que já existe podia mostrar o nome de outra.
#
# Só lê. Nada daqui é gravado: a campanha nova é montada em memória, com os campos que a plataforma aceita.
class Autonomia::Guide::CartaoDaCampanha
  LEITORES = {
    'POST campaigns' => :DaConta,
    'PATCH campaigns/:id' => :DaConta,
    'PUT campaigns/:id' => :DaConta,
    'DELETE campaigns/:id' => :DaConta,
    'POST campaign_journey/campaign_pauses/:id/resume' => :DaPausa,
    'POST campaign_journey/campaigns' => :DaJornada,
    'POST whatsapp_api_campaigns' => :DoWhatsappApi,
    'POST whatsapp_api_campaigns/:id/resume' => :DoWhatsappApi,
    'POST whatsapp_api_campaigns/:id/cancel' => :DoWhatsappApi,
    'POST email_campaigns/campaigns/:id/send_now' => :DoEmail,
    'POST email_campaigns/campaigns/:id/schedule' => :DoEmail,
    'POST email_campaigns/campaigns/:id/resume' => :DoEmail,
    'POST email_campaigns/campaigns/:id/cancel' => :DoEmail,
    'DELETE email_campaigns/campaigns/:id' => :DoEmail
  }.freeze
  # Quem não alcança as campanhas não lê o conteúdo delas pelo cartão.
  CHAVE = 'campaign_view'.freeze

  # nil quando a ação não é de campanha, a pessoa não alcança as campanhas ou a campanha não é desta conta.
  def self.para(account:, account_user:, acao:, caminho:, valores:)
    leitor = LEITORES[acao.to_s]
    return unless leitor && account_user&.permission_granted?(CHAVE)

    lida = const_get(leitor).new(account: account, acao: acao.to_s, id: caminho['id'], valores: valores)
    new(lida) if lida.existe?
  end

  def initialize(lida)
    @lida = lida
  end

  # As linhas, já com o rótulo. O que não deu para saber não vira linha.
  def linhas
    itens = { nome: @lida.nome, canal: @lida.canal, para_quem: @lida.para_quem }
    itens.merge!(quando: @lida.quando, assina: @lida.assina, assunto: @lida.assunto, outro_assunto: @lida.outro_assunto) if @lida.envia?
    itens.compact_blank.map { |item, valor| "#{rotulo(item)}: #{valor}" }
  end

  # A mensagem fecha o cartão, separada, como o cliente a recebe. Com duas versões, as duas.
  def mensagem
    return if !@lida.envia? || @lida.mensagem.blank?

    textos = { @lida.titulo_da_mensagem => @lida.mensagem }
    textos = { uma_parte: @lida.mensagem, outra_parte: @lida.segunda } if @lida.segunda.present?
    textos.map { |titulo, conteudo| "\n#{rotulo(titulo)}:\n#{conteudo}" }.join("\n")
  end

  # Os campos do pedido que as linhas já contam; o resto continua aparecendo como em qualquer ação.
  delegate :contados, to: :@lida

  private

  def rotulo(item) = I18n.t("autonomia.guide.campanha.#{item}")
end
