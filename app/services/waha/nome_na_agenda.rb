# #4260 — o que o celular de uma caixa sabe sobre o nome de um contato: o nome salvo na agenda, o do perfil e quem pôs o da
# agenda (Waha::AgendaDoContato#origem). Vale para a caixa WAHA e para a híbrida.
#
# A resposta fica guardada por GUARDA, com quem pôs o nome naquela hora: o nome da agenda muda pouco, e quem só mostra o nome
# não consulta de novo. Quem troca o nome do contato pede uma resposta ATUAL. O motor recebe no máximo uma consulta de nome por
# sessão a cada Waha::NomeDoContato::RITMO, do painel e do job somados; como nenhuma dura mais que isso, duas pessoas na mesma
# conversa nunca fazem duas ao mesmo tempo. O celular que não respondeu fica PAUSA sem nova consulta do painel.
class Waha::NomeNaAgenda
  Leitura = Struct.new(:agenda, :perfil, :origem)

  GUARDA = 7.days
  ATUAL = 2.minutes
  PAUSA = 5.minutes
  TIMEOUT = 5
  TIMEOUT_DO_PAINEL = 3

  # As leituras dos outros celulares da conta, uma a uma e só enquanto quem chama precisa, primeiro as das caixas em que o
  # contato já conversou. O bloco lê um celular; nil é sem resposta e conta como dúvida, menos na caixa em que ele nunca
  # conversou: um celular parado não segura os nomes da conta inteira.
  def self.outras(contact, inbox)
    conversou = contact.contact_inboxes.pluck(:inbox_id)
    caixas = (caixas_com_celular(contact.account) - [inbox]).partition { |caixa| conversou.include?(caixa.id) }.flatten
    leituras = caixas.lazy.map { |caixa| [caixa, yield(new(contact: contact, inbox: caixa))] }
    leituras.reject { |caixa, leitura| leitura.nil? && conversou.exclude?(caixa.id) }.map(&:last)
  end

  # A caixa cujo celular conhece o contato: a da conversa ou, no site, no e-mail, no Instagram e na oficial, a do WhatsApp em
  # que ele conversou por último, de preferência conectada. nil: nenhum celular o conhece.
  def self.caixa_do_celular(contact, inbox)
    return inbox if inbox && sessao_de(inbox)

    caixas = onde_conversou(contact).select { |caixa| sessao_de(caixa) }
    caixas.find { |caixa| new(contact: contact, inbox: caixa).conectado? } || caixas.first
  end

  # As caixas do contato, da conversa mais recente para a mais antiga.
  def self.onde_conversou(contact)
    ultima = contact.conversations.group(:inbox_id).maximum(:last_activity_at)
    contact.contact_inboxes.includes(inbox: :channel).filter_map(&:inbox).sort_by { |caixa| [ultima[caixa.id].to_f, caixa.id] }.reverse
  end

  def self.caixas_com_celular(account)
    hibridas = WhatsappHybrid::Connection.where(account_id: account.id).pluck(:inbox_id)
    account.inboxes.where(channel_type: 'Channel::Api').includes(:channel).select { |caixa| sessao_de(caixa).present? } +
      account.inboxes.where(channel_type: 'Channel::Whatsapp', id: hibridas)
  end

  # A vez da sessão no motor: quem não a conseguiu não consulta.
  def self.vez?(sessao)
    ::Redis::Alfred.set("waha:nome_do_contato:ritmo:#{sessao}", 1, nx: true, ex: Waha::NomeDoContato::RITMO.to_i)
  end

  def self.sessao_de(inbox)
    canal = inbox.channel
    return WhatsappHybrid::Connection.find_by(inbox_id: inbox.id)&.session_name if canal.is_a?(Channel::Whatsapp)

    canal.additional_attributes.to_h['session'].presence if canal.try(:waha_provider?)
  end

  def initialize(contact:, inbox:, client: nil)
    @contact = contact
    @inbox = inbox
    @client = client
  end

  def sessao
    return @sessao if defined?(@sessao)

    @sessao = self.class.sessao_de(@inbox)
  end

  # Na híbrida, só o celular do número da caixa: a agenda de outro aparelho não diz o nome de ninguém daqui.
  def conectado?
    return WhatsappHybrid::Connection.find_by(inbox_id: @inbox.id, status: 'connected')&.same_number? if @inbox.channel.is_a?(Channel::Whatsapp)

    !Waha::Conexao.abertas.where(inbox_id: @inbox.id).where.not(caiu_em: nil).exists?
  end

  # Para o job: a resposta guardada há menos de `validade` ou uma nova. O bloco roda só quando há consulta a fazer e pede ali
  # a vez da sessão. Quem espera o primeiro nome da pessoa passa zero: não pode ler o vazio de um minuto atrás.
  def ler(validade: ATUAL)
    return unless sessao && chat_id

    guardada(validade) || begin
      yield if block_given?
      consultar(TIMEOUT)
    end
  end

  # A última resposta do celular, sem consultar.
  def guardada(validade = GUARDA)
    dados = Rails.cache.read(chave) if sessao && chat_id
    Leitura.new(*dados['leitura']) if dados && Time.zone.at(dados['em']).after?(validade.ago)
  end

  # Para a tela: nunca levanta nem espera. Desconectado, sem vez ou sem resposta, devolve nil.
  def consultar_para_o_painel
    return unless sessao && chat_id && conectado? && !Rails.cache.exist?(chave_da_pausa) && self.class.vez?(sessao)

    consultar(TIMEOUT_DO_PAINEL)
  rescue Waha::NomeDoContato::SemResposta => e
    Rails.logger.info("[waha] nome na agenda: sem resposta contact=#{@contact.id} #{e.message}")
    Rails.cache.write(chave_da_pausa, true, expires_in: PAUSA)
    nil
  end

  private

  # A mensagem do Waha::Client::Error traz o telefone no endereço do pedido: só a classe e o status seguem.
  def consultar(timeout)
    lida = leitura(client.contact(session: sessao, chat_id: chat_id, timeout: timeout).to_h)
    Rails.cache.write(chave, { 'leitura' => lida.to_a, 'em' => Time.current.to_i }, expires_in: GUARDA)
    lida
  rescue Waha::Client::Error => e
    raise Waha::NomeDoContato::SemResposta, "#{e.class} status=#{e.status.inspect}", cause: nil
  end

  def leitura(dados)
    agenda = dados['name'].to_s.squish.presence
    agenda = nil if agenda && Waha::NomeAutomatico.automatico?(agenda, @contact)
    origem = Waha::AgendaDoContato.new(client: nil, session: sessao, contact: @contact).origem(agenda) if agenda
    Leitura.new(agenda, (dados['pushname'] || dados['pushName']).to_s.squish.presence, origem)
  end

  def chat_id
    @chat_id ||= Waha::ContactChatId.do_contato(@contact)
  end

  def client
    @client ||= @inbox.channel.is_a?(Channel::Whatsapp) ? Waha::Client.new : ConversaCanal::ClienteDoMotor.para(@inbox.channel)
  end

  def chave
    "waha/nome_na_agenda/#{sessao}/#{chat_id}"
  end

  def chave_da_pausa
    "waha/nome_na_agenda/pausa/#{sessao}"
  end
end
