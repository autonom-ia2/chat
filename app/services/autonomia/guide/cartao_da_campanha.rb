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
  # Apagar e cancelar não mandam nada: "quando sai" ali seria mentira.
  NAO_ENVIAM = ['DELETE campaigns/:id', 'POST whatsapp_api_campaigns/:id/cancel',
                'POST email_campaigns/campaigns/:id/cancel', 'DELETE email_campaigns/campaigns/:id'].freeze
  # Quem não alcança as campanhas não lê o conteúdo delas pelo cartão.
  CHAVE = 'campaign_view'.freeze

  # nil quando a ação não é de campanha, a pessoa não alcança as campanhas ou a campanha não é desta conta.
  def self.para(account:, account_user:, acao:, caminho:, valores:)
    leitor = LEITORES[acao.to_s]
    return unless leitor && account_user&.permission_granted?(CHAVE)

    lida = const_get(leitor).new(account: account, acao: acao.to_s, id: caminho['id'], valores: valores)
    new(acao.to_s, lida) if lida.existe?
  end

  def initialize(acao, lida)
    @acao = acao
    @lida = lida
  end

  # As linhas, já com o rótulo. O que não deu para saber não vira linha. A mensagem fecha o cartão, separada, como o cliente
  # a recebe.
  def linhas
    itens = { nome: @lida.nome, canal: @lida.canal, para_quem: @lida.para_quem }
    itens.merge!(quando: @lida.quando, assina: @lida.assina, assunto: @lida.assunto) if envia?
    itens.compact_blank.map { |item, valor| "#{rotulo(item)}: #{valor}" }
  end

  def mensagem
    "\n#{rotulo(:mensagem)}:\n#{@lida.mensagem}" if envia? && @lida.mensagem.present?
  end

  # Os campos do pedido que as linhas já contam; o resto continua aparecendo como em qualquer ação.
  delegate :contados, to: :@lida

  private

  def envia? = NAO_ENVIAM.exclude?(@acao)
  def rotulo(item) = I18n.t("autonomia.guide.campanha.#{item}")
end
