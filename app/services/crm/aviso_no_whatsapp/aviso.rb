# O que um aviso diz e para onde ele leva (#4010), montado dos ids na hora de mandar e na hora de o agente reconhecer quem recebeu.
#
# Nunca leva dado do cliente: nem nome, nem fala, nem telefone. Quem recebe digitou o número sem conferir por código, e um dígito errado
# mandaria a conversa de um cliente a um desconhecido. O link pede login, e o nome e a fala estão lá.
#
# dados: { 'caso' => ... } e o que o caso pede.
# - `wants` e `price`, com 'conversation_id': alguém quer comprar, ou perguntou um preço.
# - `direct_stopped`, com 'inbox_id': o Direct ficou sem ninguém respondendo.
# - `summary` e `alert`: o resumo e o alerta dos Anúncios.
# 'em' é a hora em que o aviso saiu, que a Marca guarda: sem ela, não há `quando` nem `linha`.
#
# O texto sai no idioma de quem chama. A conversa é achada dentro da conta: apagada, o aviso fica sem frase, e o link abre o painel.
class Crm::AvisoNoWhatsapp::Aviso
  DA_PESSOA = %w[wants price].freeze
  DOS_ANUNCIOS = %w[summary alert].freeze
  TITULOS = 'notifications.notification_title'.freeze
  TEXTOS = 'meta_ads_sale.whatsapp'.freeze
  PAINEL = '/app/accounts/'.freeze

  attr_reader :caso

  # Como começa todo endereço do painel desta conta.
  def self.painel(account) = "#{ENV.fetch('FRONTEND_URL', '').chomp('/')}#{PAINEL}#{account.id}/"

  def initialize(account, dados)
    @account = account
    @dados = dados
    @caso = dados['caso']
  end

  # "Alguém quer comprar no seu Instagram", sem ponto no fim: no modelo, o ponto é do corpo.
  def frase
    return if DA_PESSOA.include?(@caso) && conversation.nil?
    return I18n.t("#{TITULOS}.direct_parado") if @caso == 'direct_stopped'

    I18n.t("#{TEXTOS}.#{@caso}")
  end

  # A mensagem de texto livre, com o toque que abre.
  def mensagem
    I18n.t("#{TEXTOS}.#{DA_PESSOA.include?(@caso) ? 'responder' : 'resolver'}", frase: frase, url: link)
  end

  # "às 14:20" ou "ontem às 14:20", no fuso da conta.
  def quando
    fuso = Crm::Timezone::Resolver.new(account: @account).zone_or_default
    saiu = fuso.at(@dados['em'])
    I18n.t("#{TEXTOS}.recent.#{saiu.to_date == fuso.today ? 'today' : 'yesterday'}", hora: saiu.strftime('%H:%M'))
  end

  # O aviso entre outros, para a pessoa reconhecer: "Quis comprar, às 14:20: https://..."
  def linha
    I18n.t("#{TEXTOS}.recent.line", tipo: I18n.t("#{TEXTOS}.recent.#{@caso}"), quando: quando, url: link)
  end

  def link
    "#{self.class.painel(@account)}#{tela}"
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

  def conversation
    @conversation ||= @account.conversations.find_by(id: @dados['conversation_id'])
  end
end
