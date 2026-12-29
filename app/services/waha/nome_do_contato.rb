# #3330 — quando o WhatsApp informa o nome mais tarde, o nome automático do contato é trocado.
#
# Gatilho (`after_commit` de Message, config/initializers/waha_nome_do_contato.rb): mensagem do cliente ou da equipe, pelo
# painel ou pelo celular, numa caixa WAHA, com o contato ainda de nome automático (Waha::NomeAutomatico). O
# Waha::NomeDoContatoJob pergunta ao motor e grava o nome da agenda do celular ou, sem ele, o do perfil. Nome escrito por
# pessoa não dispara nada e é conferido de novo na hora de gravar, com o contato travado.
#
# Espaçamento: por contato, 1 busca por hora para as mensagens do cliente e 1 para as da equipe; por sessão, 1 consulta a
# cada 5 s; sem vaga, o job volta para a fila. As da equipe contam à parte porque o WhatsApp pode só conhecer o nome do
# perfil quando a pessoa responde: a busca da equipe não pode gastar a da resposta.
#
# #3677 — o nome que veio do WhatsApp também acompanha o perfil (Whatsapp::PerfilDoContato): quando o número muda de dono
# ou a pessoa troca o nome no WhatsApp, o contato passa a ter o nome novo. Só na mensagem do cliente e 1 busca por dia por
# contato, na mesma chave do Redis: o nome de perfil muda pouco. O contato de antes desta regra é consultado uma vez para o
# registro; nome escrito por pessoa, depois disso, não dispara mais nada.
#
# #4260 — o contato antigo, com nome diferente do WhatsApp, é acertado aos poucos por esta mesma busca: quem decide é o
# Whatsapp::NomeCerto, que pode consultar os outros celulares da conta, cada um na sua vez. O nome escrito no painel não
# dispara a busca.
#
# Não disparam: o histórico importado (`history_import`), como nos outros efeitos da Message; a nota da equipe; e o envio
# automático (campanha, automação, follow-up, Agendamento), que seria uma consulta por pessoa da lista: o nome dela é
# buscado quando ela responder.
#
# A falha do motor vira SemResposta, só com a classe e o status: a mensagem do Waha::Client::Error traz o telefone no
# endereço do pedido, e o ActiveJob põe a mensagem do erro no log ao tentar de novo.
class Waha::NomeDoContato
  # Outra consulta usou a vez da sessão: o job tenta de novo daqui a pouco.
  class SemVaga < StandardError; end
  # O motor não respondeu ou recusou a consulta.
  class SemResposta < StandardError; end

  INTERVALO = 1.hour
  INTERVALO_DO_PERFIL = 1.day
  RITMO = 5.seconds
  ESPERA = 5.seconds
  TIMEOUT = 5

  def self.after_commit(message)
    return unless buscar_para?(message)

    contato = contato_de(message)
    vez = message.incoming? ? contato.id : "equipe:#{contato.id}"
    intervalo = Waha::NomeAutomatico.automatico?(contato.name, contato) ? INTERVALO : INTERVALO_DO_PERFIL
    return unless ::Redis::Alfred.set("waha:nome_do_contato:#{vez}", 1, nx: true, ex: intervalo.to_i)

    Waha::NomeDoContatoJob.set(wait: ESPERA).perform_later(contato.id, message.inbox_id)
  rescue StandardError => e
    # A mensagem já está gravada: uma falha da fila aqui viraria erro para o conector, que criaria a mensagem de novo.
    Rails.logger.error("[waha] nome do contato (gatilho) #{e.class}")
  end

  def self.buscar_para?(message)
    return false unless (message.incoming? || da_equipe?(message)) && !message.content_attributes.to_h['history_import']
    return false unless Waha::RichNative::Inbound.waha_inbox?(message)

    nome_a_buscar?(contato_de(message), message.incoming?)
  end

  # O nome automático, na mensagem de qualquer lado; o que acompanha o perfil, só na mensagem do cliente.
  def self.nome_a_buscar?(contato, do_cliente)
    return false unless contato.is_a?(Contact)

    Waha::NomeAutomatico.automatico?(contato.name, contato) || (do_cliente && pode_mudar?(contato))
  end

  # #4260: o que uma pessoa escreveu no painel nunca muda; o que já veio da agenda do celular também não muda de novo.
  def self.pode_mudar?(contato)
    return false if Whatsapp::NomeTrocado.escrito?(contato)

    acompanha_o_perfil?(contato) || !contato.additional_attributes.to_h[Whatsapp::NomeTrocado::AGENDA_USADA]
  end

  # O nome é o último nome de perfil registrado, ou o contato ainda não tem registro (é de antes do #3677).
  def self.acompanha_o_perfil?(contato)
    registro = contato.additional_attributes.to_h[Whatsapp::PerfilDoContato::NOME]
    registro.nil? || contato.name.to_s.squish == registro
  end

  # A que saiu pelo WhatsApp, escrita por alguém. Conforme a configuração, o conector grava a do celular como nota.
  def self.da_equipe?(message)
    message.outgoing? && (!message.private? || message.content_attributes.to_h['external_echo'].present?) &&
      !Autonomia::Agents::Operate::PessoaDaEquipe.envio_automatico?(message)
  end

  # Na mensagem da equipe, quem envia é o atendente: o contato é o da conversa.
  def self.contato_de(message)
    message.incoming? ? message.sender : message.conversation.contact
  end

  def initialize(contact:, inbox:, client: ConversaCanal::ClienteDoMotor.para(inbox.channel))
    @contact = contact
    @inbox = inbox
    @client = client
  end

  def perform
    return unless sessao && chat_id && a_buscar?

    celular = Waha::NomeNaAgenda.new(contact: @contact, inbox: @inbox, client: @client)
    validade = Waha::NomeAutomatico.automatico?(@contact.name, @contact) ? 0.seconds : Waha::NomeNaAgenda::ATUAL
    trocar(celular.ler(validade: validade) { pedir_vez(sessao) })
  end

  # O nome que o contato deve ter agora pela regra do nome automático, perguntando ao motor (Waha::NomesAntigos).
  def escolha
    Waha::NomeAutomatico.escolher(@contact, **dados_do_motor)
  end

  # { agenda:, perfil: } como o motor conhece o contato agora.
  def dados_do_motor
    dados = @client.contact(session: sessao, chat_id: chat_id, timeout: TIMEOUT).to_h
    { agenda: dados['name'], perfil: dados['pushname'] || dados['pushName'] }
  rescue Waha::Client::Error => e
    raise SemResposta, "#{e.class} status=#{e.status.inspect}", cause: nil
  end

  def sessao
    @inbox.channel.additional_attributes.to_h['session'].presence
  end

  def chat_id
    Waha::ContactChatId.do_contato(@contact)
  end

  # Conferido de novo com o contato travado: o nome que uma pessoa acabou de escrever fica.
  def trocar(leitura)
    return nome_certo(leitura).aplicar unless Waha::NomeAutomatico.automatico?(@contact.name, @contact)

    @contact.with_lock do
      if Waha::NomeAutomatico.automatico?(@contact.name, @contact)
        nome = Waha::NomeAutomatico.escolher(@contact, agenda: leitura.agenda, perfil: leitura.perfil).nome
        Whatsapp::PerfilDoContato.gravar(@contact, nome: nome, perfil: leitura.perfil)
      else
        Whatsapp::PerfilDoContato.acompanhar_nome(@contact, leitura.perfil, completar: false)
      end
    end
  end

  private

  def a_buscar?
    Waha::NomeAutomatico.automatico?(@contact.name, @contact) || self.class.pode_mudar?(@contact)
  end

  def nome_certo(leitura)
    Whatsapp::NomeCerto.new(@contact, leitura: leitura, outras: -> { outras })
  end

  # O que os outros celulares da conta sabem do contato: a resposta guardada serve, para uma conta com muitos celulares não
  # consultar todos a cada mensagem. Celular desconectado não é consultado e, como o que não respondeu, entra como nil.
  def outras
    Waha::NomeNaAgenda.outras(@contact, @inbox) do |celular|
      celular.guardada || (celular.ler { pedir_vez(celular.sessao) } if celular.conectado?)
    rescue SemResposta
      nil
    end
  end

  def pedir_vez(sessao)
    raise SemVaga unless Waha::NomeNaAgenda.vez?(sessao)
  end
end
