# O que um aviso diz e para onde ele leva (#4010), montado dos ids na hora de mandar e na hora de o agente reconhecer quem recebeu.
#
# dados: { 'caso' => ... } e o que o caso pede.
# - `wants` e `price`, com 'conversation_id' e 'message_id': alguém quer comprar, ou perguntou um preço.
# - `direct_stopped`, com 'inbox_id': o Direct ficou sem ninguém respondendo.
# - `summary` e `alert`: o resumo e o alerta dos Anúncios.
#
# O texto sai no idioma de quem chama. A conversa é achada dentro da conta: apagada, o aviso fica sem frase, e o link abre o painel.
class Crm::AvisoNoWhatsapp::Aviso
  DA_PESSOA = %w[wants price].freeze
  FALA = 200
  TITULOS = 'notifications.notification_title'.freeze
  TEXTOS = 'meta_ads_sale.whatsapp'.freeze
  PAINEL = '/app/accounts/'.freeze

  def initialize(account, dados)
    @account = account
    @dados = dados
    @caso = dados['caso']
  end

  # "Mari quer comprar: “quero sim! como faço pra entrar?”", numa linha só: a variável do modelo não aceita quebra.
  def frase
    return da_pessoa if DA_PESSOA.include?(@caso)
    return I18n.t("#{TITULOS}.direct_parado") if @caso == 'direct_stopped'

    I18n.t("#{TEXTOS}.#{@caso}")
  end

  # A mensagem de texto livre, com o toque que abre.
  def mensagem
    I18n.t("#{TEXTOS}.#{DA_PESSOA.include?(@caso) ? 'responder' : 'resolver'}", frase: frase, url: link)
  end

  def link
    "#{ENV.fetch('FRONTEND_URL', '').chomp('/')}#{PAINEL}#{caminho}"
  end

  # O que vem depois de /app/accounts/: é a parte que muda no botão do modelo.
  def caminho
    "#{@account.id}/#{tela}"
  end

  private

  def tela
    return (conversation ? "conversations/#{conversation.display_id}" : 'dashboard') if DA_PESSOA.include?(@caso)
    return "settings/inboxes/#{@dados['inbox_id']}" if @caso == 'direct_stopped'

    'campaigns/meta-ads?aba=resultado'
  end

  def da_pessoa
    return if conversation.nil?

    nome = conversation.contact.name.presence || I18n.t('notifications.venda_no_direct.alguem')
    titulo = I18n.t("#{TITULOS}.venda_no_direct_#{@caso}", nome: nome.squish)
    fala.present? ? I18n.t("#{TEXTOS}.com_a_fala", titulo: titulo, fala: fala) : titulo
  end

  def conversation
    @conversation ||= @account.conversations.find_by(id: @dados['conversation_id'])
  end

  def fala
    @fala ||= conversation.messages.find_by(id: @dados['message_id'])&.content.to_s.squish.truncate(FALA)
  end
end
