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
    itens = { nome: @lida.nome, canal: @lida.canal, para_quem: para_quem }
    return rotuladas(itens) if !@lida.envia? || falta_o_publico?

    rotuladas(itens.merge(quando: @lida.quando, assina: @lida.assina, **assuntos))
  end

  # A mensagem vem separada, como o cliente a recebe. Com duas versões, as duas e quem recebe qual.
  def mensagem
    return unless @lida.envia?
    return "\n#{rotulo(:falta_o_publico)}" if falta_o_publico?

    [("\n#{@lida.divisao}" if duas_versoes?), *textos, *proximo_passo].compact_blank.join("\n").presence
  end

  # Os campos do pedido que as linhas já contam; o resto continua aparecendo como em qualquer ação.
  delegate :contados, to: :@lida

  private

  def para_quem = (@para_quem ||= @lida.para_quem)

  # Só quando a campanha sabe para quem ia e ninguém foi escolhido: não há o que conferir antes disso.
  def falta_o_publico? = @lida.envia? && @lida.pede_publico? && para_quem.blank?
  def duas_versoes? = @lida.segunda.present? || @lida.outro_assunto.present?

  def textos
    primeira = @lida.segunda.present? ? :versao_1 : @lida.titulo_da_mensagem
    itens = { versao_2: @lida.segunda, nas_24h: @lida.texto_livre }
    { primeira => @lida.mensagem }.merge(itens).compact_blank.map { |titulo, conteudo| "\n#{rotulo(titulo)}:\n#{conteudo}" }
  end

  # O que falta fica no fim, perto dos botões, com o que a pessoa pode fazer.
  def proximo_passo
    return "\n#{rotulo(:hoje_ninguem)}" if @lida.vazio?

    "\n#{rotulo(:falta_a_mensagem)}" if textos.any? { |texto| texto.include?(rotulo(:falta_preencher)) }
  end

  def assuntos
    return { assunto: @lida.assunto } if @lida.outro_assunto.blank?

    { assunto_1: @lida.assunto, assunto_2: @lida.outro_assunto }
  end

  def rotuladas(itens) = itens.compact_blank.map { |item, valor| "#{rotulo(item)}: #{valor}" }
  def rotulo(item) = I18n.t("autonomia.guide.campanha.#{item}")
end
