# #4260 — o que o celular de uma caixa sabe sobre o nome de um contato: o nome salvo na agenda, o do perfil e quem pôs o da
# agenda (Waha::AgendaDoContato#origem). Vale para a caixa WAHA e para a híbrida.
#
# A resposta fica guardada por CACHE, para abrir a mesma conversa de novo não repetir a consulta. O celular que não respondeu
# fica PAUSA sem nova consulta do painel, para a tela não esperar outra vez.
class Waha::NomeNaAgenda
  Leitura = Struct.new(:agenda, :perfil, :origem)

  CACHE = 2.minutes
  PAUSA = 1.minute
  TIMEOUT = 5
  TIMEOUT_DO_PAINEL = 3

  # As caixas com celular em que o contato já conversou.
  def self.caixas(contact)
    contact.inboxes.where(channel_type: ['Channel::Api', 'Channel::Whatsapp']).includes(:channel).distinct.select do |caixa|
      sessao_de(caixa).present?
    end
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

  # O bloco roda só quando há consulta a fazer: quem chama do job pede ali a vez da sessão.
  def ler(timeout: TIMEOUT)
    return unless sessao && chat_id

    dados = Rails.cache.fetch(chave, expires_in: CACHE) do
      yield if block_given?
      consultar(timeout)
    end
    leitura(dados)
  end

  # Para a tela: nunca levanta. Sem resposta, devolve nil.
  def ler_para_o_painel
    return if sessao.blank? || Rails.cache.exist?(chave_da_pausa)

    ler(timeout: TIMEOUT_DO_PAINEL)
  rescue Waha::NomeDoContato::SemResposta => e
    Rails.logger.info("[waha] nome na agenda: sem resposta contact=#{@contact.id} #{e.message}")
    Rails.cache.write(chave_da_pausa, true, expires_in: PAUSA)
    nil
  end

  private

  # A mensagem do Waha::Client::Error traz o telefone no endereço do pedido: só a classe e o status seguem.
  def consultar(timeout)
    dados = client.contact(session: sessao, chat_id: chat_id, timeout: timeout).to_h
    { 'agenda' => dados['name'].to_s.squish, 'perfil' => (dados['pushname'] || dados['pushName']).to_s.squish }
  rescue Waha::Client::Error => e
    raise Waha::NomeDoContato::SemResposta, "#{e.class} status=#{e.status.inspect}", cause: nil
  end

  def leitura(dados)
    agenda = dados['agenda'].presence
    agenda = nil if agenda && Waha::NomeAutomatico.automatico?(agenda, @contact)
    origem = Waha::AgendaDoContato.new(client: nil, session: sessao, contact: @contact).origem(agenda) if agenda
    Leitura.new(agenda, dados['perfil'].presence, origem)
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
