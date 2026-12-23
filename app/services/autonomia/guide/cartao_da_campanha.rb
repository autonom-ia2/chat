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

  # O que muda no resto do cartão: a frase com a hora marcada, até quando dá para cancelar e, faltando algo, o botão que
  # leva ao conserto no lugar do "Sim".
  def decisao = { frase: @lida.frase, volta: @lida.volta, conserto: conserto }.compact

  # As linhas, já com o rótulo. O que não deu para saber não vira linha, e o nome só entra quando a frase não o diz.
  def linhas
    itens = { nome: (@lida.nome unless @lida.frase), canal: @lida.canal, para_quem: para_quem }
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
  def falta_a_mensagem? = @lida.envia? && textos.any? { |texto| texto.include?(rotulo(:falta_preencher)) }

  # Público escolhido, mas ninguém nele receberia. Com hora marcada, ainda pode ganhar gente até lá.
  def ninguem_agora? = para_quem.present? && @lida.vazio? && @lida.manda_agora?

  def conserto
    qual = falta_o_publico? || ninguem_agora? ? 'publico' : ('mensagem' if falta_a_mensagem?)
    { rotulo: rotulo("conserto.#{qual}.rotulo"), pedido: rotulo("conserto.#{qual}.pedido") } if qual
  end

  def duas_versoes? = @lida.segunda.present? || @lida.outro_assunto.present?

  def textos
    @textos ||= com_titulo(mensagens)
  end

  def mensagens
    primeira = @lida.segunda.present? ? :versao_1 : @lida.titulo_da_mensagem
    itens = { versao_2: @lida.segunda, nas_24h: @lida.texto_livre }
    { primeira => @lida.mensagem }.merge(itens).compact_blank
  end

  def com_titulo(itens) = itens.map { |titulo, conteudo| "\n#{rotulo(titulo)}:\n#{conteudo}" }

  # O que falta fica no fim, perto do botão que resolve.
  def proximo_passo
    return "\n#{rotulo(ninguem_agora? ? :agora_ninguem : :hoje_ninguem)}" if @lida.vazio?

    "\n#{rotulo(:falta_a_mensagem)}" if falta_a_mensagem?
  end

  def assuntos
    return { assunto: @lida.assunto } if @lida.outro_assunto.blank?

    { assunto_1: @lida.assunto, assunto_2: @lida.outro_assunto }
  end

  def rotuladas(itens) = itens.compact_blank.map { |item, valor| "#{rotulo(item)}: #{valor}" }
  def rotulo(item) = I18n.t("autonomia.guide.campanha.#{item}")
end
