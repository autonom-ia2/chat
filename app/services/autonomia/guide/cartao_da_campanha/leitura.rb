# O que todo leitor de campanha do cartão responde. Cada um diz de onde tira; aqui fica como se escreve para a pessoa.
class Autonomia::Guide::CartaoDaCampanha::Leitura
  include Autonomia::Guide::CartaoDaCampanha::Publico
  include Autonomia::Guide::CartaoDaCampanha::TextoDoCliente
  include Autonomia::Guide::CartaoDaCampanha::Versoes

  # Apagar e cancelar não mandam nada: "quando sai" ali seria mentira.
  NAO_ENVIAM = ['DELETE campaigns/:id', 'POST whatsapp_api_campaigns/:id/cancel',
                'POST email_campaigns/campaigns/:id/cancel', 'DELETE email_campaigns/campaigns/:id'].freeze

  def initialize(account:, acao:, id:, valores:)
    @account = account
    @acao = acao
    @id = id
    @valores = valores
  end

  def envia? = NAO_ENVIAM.exclude?(@acao)
  def existe? = true
  def pede_publico? = false
  def assunto = nil
  def outro_assunto = nil
  def mensagem = nil
  def segunda = nil
  def divisao = nil
  def texto_livre = nil
  def titulo_da_mensagem = :mensagem
  def assina = nil
  def contados = []

  private

  def texto(chave, **valores) = I18n.t("autonomia.guide.campanha.#{chave}", **valores)

  # "Vendas (WhatsApp Oficial)": o nome que a conta deu à caixa e o que ela é.
  def caixa_e_canal(caixa, tipo) = caixa && "#{caixa.name} (#{texto("canais.#{tipo}")})"

  def agora = texto('agora')

  # Hora vazia ou que já passou sai assim que confirmar. A hora é a da conta, com o dia da semana.
  def quando_sai(hora)
    return agora if hora.blank? || hora <= Time.current

    hora = hora.in_time_zone(fuso)
    hora.strftime(texto('formato_da_hora', dia: texto('dias')[hora.wday]))
  end

  def fuso = ::Crm::Timezone::Resolver.new(account: @account).zone_or_default
end
