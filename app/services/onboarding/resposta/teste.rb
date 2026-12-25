# A primeira resposta (#4087, termo 5.7): alguém manda um "oi" para o WhatsApp que acabou de conectar (`inbox`), e o
# agente, ainda desligado para todo o resto, responde. Quem guarda a trava é `Autonomia::Agents::Teste`; aqui fica o que a
# tela mostra.
class Onboarding::Resposta::Teste
  # A última do cliente e a resposta inteira, que sai em até cinco pedaços.
  FALAS = 6
  OUTRAS = 3
  COMECO = 40

  def initialize(account, inbox)
    @account = account
    @inbox = inbox
    @trava = Autonomia::Agents::Teste.new(account)
  end

  # Só onde o agente consegue responder; senão ela esperaria à toa, e a tela oferece as conversas.
  def comecar
    return if agente.nil? || numero.nil? || !responde?

    @trava.comecar!(agent: agente, inbox: @inbox, texto: I18n.t('onboarding.resposta.oi', empresa: empresa))
  end

  # situacao: sem_teste | esperando | respondendo | respondeu | chave | ligado
  def to_h
    return { situacao: 'ligado' } if ligado?

    etapa.na_caixa(@inbox) || sem_chave_nenhuma || do_teste
  end

  # "É o teste": a pessoa reconheceu a conversa na tela.
  def escolher(conversa_id)
    conversa = marca && @inbox.conversations.find_by(id: conversa_id)
    mensagem = conversa && chegaram(conversa).order(:id).last
    return if mensagem.nil?

    responder(conversa, mensagem) if @trava.assumir!(conversa, mensagem, como: 'toque')
  end

  # A resposta não veio: pede de novo pela última mensagem de quem escreveu. `retomar`: ela pediu, então a conversa volta
  # para o agente mesmo que alguém da equipe tenha ficado com ela.
  def tentar_de_novo(retomar:)
    conversa = da_marca
    mensagem = conversa.messages.incoming.order(:id).last if conversa
    return if mensagem.nil?

    @trava.retomar!(conversa) if retomar
    responder(conversa, mensagem)
  end

  def desfazer
    @trava.desfazer!(@inbox)
  end

  def mandar
    return false if marca.nil? || numero.nil?

    Onboarding::Resposta::OiDoGuia.new(account: @account, inbox: @inbox, numero: numero, texto: marca['texto']).perform
  end

  # -> nil quando ligou; :falta_chave quando a conta ainda não tem a dela.
  def ligar
    return :sem_teste if marca.nil?

    return @trava.ligar!(@inbox) if chave_propria?

    etapa.esperar!(@inbox, agente)
    :falta_chave
  end

  private

  def do_teste
    return { situacao: 'sem_teste' } if marca.nil? || numero.nil?

    { numero: numero, link: link, texto: marca['texto'], guia_manda: guia_manda?, chave_propria: chave_propria?,
      **(marca['conversa_id'] ? da_conversa : { situacao: 'esperando', outras: outras }) }
  end

  # O nosso limite acabou: o que foi montado fica, e com a chave dela o teste segue de onde estava.
  def sem_chave_nenhuma
    return if credencial.present? || agente.nil? || numero.nil? || !Autonomia::Agents::Config.enabled?(@account)

    { situacao: 'chave', falta: nil, limite: true }
  end

  def etapa
    @etapa ||= Onboarding::Chave::Etapa.new(@account)
  end

  # O teste desta caixa.
  def marca
    @trava.marca_da(@inbox)
  end

  # A conversa do teste, se já chegou.
  def da_marca
    @inbox.conversations.find_by(id: marca['conversa_id']) if marca
  end

  def agente
    Onboarding::Montagem::Montador.montado(@account).agente
  end

  def responder(conversa, mensagem)
    Autonomia::Agents::Operate::ReplyJob.perform_later(conversa.id, mensagem.id)
  end

  def empresa
    Onboarding::Montagem::Ficha.new(@account).identidade.to_h['nome'].presence || @account.name
  end

  # Nesta caixa: o agente pode já atender em outra.
  def ligado?
    porta = Autonomia::Agents::AgentInbox.kept.porta.find_by(account_id: @account.id, inbox_id: @inbox.id)
    porta.present? && porta.agent == agente && porta.agent.atende_cliente?
  end

  def responde?
    Autonomia::Agents::Config.enabled?(@account) && credencial.present?
  end

  def chave_propria?
    credencial.to_h[:source] == :hook
  end

  def credencial
    Crm::Ai::CredentialResolver.new(account: @account).resolve
  end

  def guia_manda?
    caixa = Onboarding::Resposta::OiDoGuia.caixa
    caixa.present? && caixa.id != @inbox.id
  end

  # O WhatsApp da caixa, com + e o código do país. Outro canal não tem link para mandar "oi".
  def numero
    canal = @inbox.channel
    return Waha::NumeroDoCelular.de(canal) if @inbox.api?

    canal.phone_number.to_s.delete_prefix('whatsapp:').presence if @inbox.whatsapp? || (@inbox.twilio? && canal.whatsapp?)
  end

  def link
    "https://wa.me/#{numero.delete('+')}?text=#{ERB::Util.url_encode(marca['texto'])}"
  end

  def comecou_em
    Time.zone.at(marca['comecou_em'])
  end

  def chegaram(conversa)
    conversa.messages.incoming.where(private: false).where(created_at: comecou_em..)
  end

  # Quem escreveu enquanto ela espera, sem o texto do link: pode ser o teste com outras palavras, ou um cliente.
  def outras
    recentes = @inbox.conversations.where.not(id: Array(marca['nao_e'])).where(last_activity_at: comecou_em..)
                     .includes(:contact).order(last_activity_at: :desc).limit(OUTRAS * 3)
    recentes.filter_map { |conversa| outra(conversa) }.first(OUTRAS)
  end

  def outra(conversa)
    mensagem = chegaram(conversa).order(:id).last
    return if mensagem.nil? || Crm::WhatsappGroupDetector.group_conversation?(conversa)

    { id: conversa.id, **quem(conversa.contact), comeco: mensagem.content.to_s.squish.truncate(COMECO, separator: ' ').presence }
  end

  def quem(contato)
    { nome: contato.name.presence, telefone: contato.phone_number.presence }
  end

  def da_conversa
    conversa = da_marca
    return { situacao: 'sem_teste' } if conversa.nil?

    falharam, falas = falas_de(conversa).partition(&:failed?)
    na_duvida, nao_sairam = falharam.partition { |mensagem| duvida?(mensagem) }
    { conversa: conversa.display_id, pelo_toque: marca['como'] == 'toque', nao_sairam: nao_sairam.map(&:id), na_duvida: na_duvida.map(&:id),
      **quem(conversa.contact), **resposta_em(falas) }
  end

  # Só o cliente e o agente: o que alguém da equipe escreveu não é resposta dele. A que o WhatsApp não entregou não conta
  # como resposta: a que não saiu a tela reenvia sozinha; a que está na dúvida, só quando ela pede.
  def falas_de(conversa)
    todas = conversa.messages.where(private: false, message_type: %i[incoming outgoing]).where(id: marca['mensagem_id']..).order(:id)
    todas.select { |mensagem| mensagem.incoming? || do_agente?(mensagem) }
  end

  # Falhou sem dizer se saiu: reenviada, ela pode chegar duas vezes. É o híbrido que ficou sem resposta, e a do QR Code, em
  # que o conector só conta a última de três tentativas.
  def duvida?(mensagem)
    atributos = mensagem.content_attributes.to_h
    atributos[WhatsappHybrid::WebTransport::OUTCOME_KEY] == 'uncertain' || atributos[Waha::NotaDeEnvio::MARCA].present?
  end

  def resposta_em(falas)
    onde = falas.index { |mensagem| do_agente?(mensagem) }
    inicio = [(onde || falas.size) - 1, 0].max
    na_tela = falas[inicio, FALAS].to_a.map { |mensagem| { texto: mensagem.content.to_s, do_agente: do_agente?(mensagem) } }
    return { situacao: 'respondendo', falas: na_tela } if onde.nil?

    { situacao: 'respondeu', falas: na_tela, segundos: [(falas[onde].created_at - falas.first.created_at).round, 1].max }
  end

  def do_agente?(mensagem)
    mensagem.outgoing? && mensagem.sender_type == 'AgentBot'
  end
end
