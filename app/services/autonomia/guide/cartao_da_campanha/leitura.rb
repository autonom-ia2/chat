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
  # Não se sabe de qual caixa ela sai, ou a escolhida não manda campanha.
  def falta_a_caixa? = false

  # nil quando o número não é o que falta: o público não recebe por nenhum.
  def conserto_da_caixa(account_user)
    pedido = ::Autonomia::Guide::CartaoDaCampanha::CaixaDoPedido.new(@account, @acao, account_user)
    motivo = pedido.motivo(campos(@valores))
    return if motivo == :publico

    ::Autonomia::Guide::CartaoDaCampanha::EscolhaDoNumero.new(pedido.servem(campos(@valores)), motivo || :conectar).conserto
  end

  # Sem ninguém no público, a mensagem espera: antes vem quem recebe.
  def publico_antes_da_mensagem? = false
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

    return escrita('no_dia', pessoas, dia: dia, hora: hora_curta) if marcada

    escrita(quando == agora ? 'agora' : 'sem_hora', pessoas)
  end

  # A frase de quem escolhe mandar já, depois que a hora marcada passou (`HoraMarcada`).
  def frase_de_agora(pessoas) = escrita('agora', pessoas)

  # O pedido traz a hora do envio: criar, agendar ou mudar a hora.
  def muda_a_hora? = @valores['scheduled_at'].present?

  # Já tem uma hora marcada: dizer "Não" à nova não a desmarca.
  def ja_marcada? = false

  # Fora do horário em que a conta deixa mandar, a mensagem espera ele abrir.
  def espera_o_horario? = true

  # Com o envio andando, ainda dá para cancelar o de quem não recebeu.
  def para_no_meio? = false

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

  # O pedido traz uma hora que já passou, e a plataforma mandaria agora. A folga é a do disparo, que roda a cada 5 minutos.
  def vencida?
    muda_a_hora? && marcada.nil? && hora.present? && hora < 5.minutes.ago
  rescue ArgumentError
    false
  end

  private

  # A hora marcada, como a plataforma a lê; ArgumentError quando não é uma hora.
  def hora = nil

  def escrita(quando, pessoas, **) = texto("#{pessoas ? 'frase_com_pessoas' : 'frase'}.#{quando}", nome: nome, pessoas: pessoas, **)

  # "24/12 (quinta)". Longe de hoje, com o ano: um ano trocado não pode passar despercebido.
  def dia
    formato = marcada > 6.months.from_now ? 'dia_com_ano' : 'dia'
    marcada.strftime(texto(formato, semana: texto('dias')[marcada.wday]))
  end

  # "10h", ou "10h30".
  def hora_curta = marcada.strftime(texto(marcada.min.zero? ? 'hora_cheia' : 'hora_quebrada'))

  def canal_da(caixa) = ::Autonomia::Guide::CartaoDaCampanha::CaixaDoPedido.canal_de(caixa)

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
