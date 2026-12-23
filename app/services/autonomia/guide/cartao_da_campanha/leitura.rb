# O que todo leitor de campanha do cartão responde. Cada um diz de onde tira; aqui fica como se escreve para a pessoa.
class Autonomia::Guide::CartaoDaCampanha::Leitura
  include Autonomia::Guide::CartaoDaCampanha::Publico
  include Autonomia::Guide::CartaoDaCampanha::TextoDoCliente
  include Autonomia::Guide::CartaoDaCampanha::Versoes

  # Apagar e cancelar não mandam nada: "quando sai" ali seria mentira.
  NAO_ENVIAM = ['DELETE campaigns/:id', 'POST whatsapp_api_campaigns/:id/cancel',
                'POST email_campaigns/campaigns/:id/cancel', 'DELETE email_campaigns/campaigns/:id'].freeze
  # As que mandam uma campanha pela primeira vez. Mudar e retomar ficam com a frase de quem entendeu o pedido.
  MANDAM = ['POST campaigns', 'POST campaign_journey/campaigns', 'POST whatsapp_api_campaigns',
            'POST email_campaigns/campaigns/:id/send_now', 'POST email_campaigns/campaigns/:id/schedule'].freeze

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

  # A campanha que sai mesmo para as pessoas: o convite no site e o rascunho de e-mail não saem.
  def sai? = true
  def manda_agora? = manda? && quando == agora

  # Escrita aqui, e não pelo modelo de IA: "Disparar" parece agora, mesmo com a hora marcada.
  def frase
    return unless manda? && nome.present?
    return texto('frase.no_dia', nome: nome, quando: dia_e_hora) if marcada

    texto(manda_agora? ? 'frase.agora' : 'frase.sem_hora', nome: nome)
  end

  # Até a hora marcada dá para cancelar ou apagar, em todos os canais. nil: não tem volta.
  def volta = (texto('volta.agendada', quando: dia_e_hora) if envia? && marcada)

  private

  def manda? = MANDAM.include?(@acao) && sai?

  # A hora marcada, como a plataforma a lê; ArgumentError quando não é uma hora.
  def hora = nil

  # Só a que ainda vai chegar, no fuso da conta.
  def marcada
    prevista = hora
    prevista.in_time_zone(fuso) if prevista&.future?
  rescue ArgumentError
    nil
  end

  # "24/12, às 10h", ou "24/12, às 10h30".
  def dia_e_hora = marcada.strftime(texto(marcada.min.zero? ? 'dia_e_hora_cheia' : 'dia_e_hora'))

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
