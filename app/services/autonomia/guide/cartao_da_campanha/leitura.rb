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
  def pede_mensagem? = true
  # O público é lido na hora do envio, e não quando a campanha é marcada.
  def por_etiqueta? = false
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
  def manda? = MANDAM.include?(@acao) && sai?

  # Falta algo que a plataforma exige da mensagem para mandar.
  def incompleta? = manda? && mensagem.blank?

  # Escrita aqui, e não pelo modelo de IA: "Disparar" parece agora, mesmo com a hora marcada. Com quantas pessoas, quando
  # dá para saber: é o que mais pesa antes do "Sim". Sem isso, com o nome da campanha.
  def frase(pessoas = nil)
    return unless manda? && nome.present?

    frases = pessoas ? 'frase_com_pessoas' : 'frase'
    return texto("#{frases}.no_dia", nome: nome, pessoas: pessoas, dia: dia, hora: hora_curta) if marcada

    texto("#{frases}.#{quando == agora ? 'agora' : 'sem_hora'}", nome: nome, pessoas: pessoas)
  end

  # Até a hora marcada dá para cancelar ou apagar, em todos os canais. nil: não tem volta.
  def volta = (texto('volta.agendada') if envia? && marcada)

  # A hora marcada que ainda vai chegar, no fuso da conta. Lida uma vez só: ela pode passar com o cartão pela metade.
  def marcada
    return @marcada if defined?(@marcada)

    prevista = hora
    @marcada = (prevista.in_time_zone(fuso) if prevista&.future?)
  rescue ArgumentError
    @marcada = nil
  end

  private

  # A hora marcada, como a plataforma a lê; ArgumentError quando não é uma hora.
  def hora = nil

  # "24/12 (quinta)". Longe de hoje, com o ano: um ano trocado não pode passar despercebido.
  def dia
    formato = marcada > 6.months.from_now ? 'dia_com_ano' : 'dia'
    marcada.strftime(texto(formato, semana: texto('dias')[marcada.wday]))
  end

  # "10h", ou "10h30".
  def hora_curta = marcada.strftime(texto(marcada.min.zero? ? 'hora_cheia' : 'hora_quebrada'))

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
