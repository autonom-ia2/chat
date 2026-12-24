# O PDF DA APÓLICE PARA O CLIENTE (#4146): "me manda a apólice" sai na hora, junto com a resposta do agente. A ferramenta marca o
# cartão (`posicao: 'antes'`), como no PDF da cotação de auto, e o `Operate::CartoesAntesDaFala` o posta sob o lock da conversa,
# antes da fala. É o mesmo arquivo que a corretora guardou no seguro, sem cópia.
#
# SÓ PARA QUEM É DELE. Na hora de postar é conferido de novo, no banco: quem escreve deste número está reconhecido e o seguro é dele
# (Carteira::ClienteDoNumero#seguros), o PDF ainda é o que o cartão marcou e já se sabe que ele é deste seguro
# (Carteira::Coberturas.pdf_reconhecido?). O PDF guardado por engano pode ser de outra pessoa: sem isso, quem manda é a equipe.
#
# ONDE (`onde`): só no WhatsApp. No Instagram, no Messenger, no site e no e-mail (#4147) ele vai para a conversa que o segurado já tem com a
# corretora no WhatsApp, se o número dela é dele e o canal ainda aceita a fala do agente; aqui fica uma nota para a equipe. Sem essa
# conversa, ou com uma pessoa atendendo nela, a equipe manda.
#
# UMA VEZ. O cliente que pede de novo antes de ver o arquivo não recebe dois (`enviada_ha_pouco?`); quem diz que não chegou recebe
# outro (`de_novo`). Vale a hora em que ele escreveu: "manda em pdf", escrito enquanto o arquivo saía, é o mesmo pedido, mesmo que o
# modelo o leia como reenvio (`AINDA_SAINDO`). A nota privada (há uma pessoa na conversa) e o envio que falhou não contam: não chegaram a ele.
#
# O AGENTE DISSE QUE FOI, E NÃO FOI (`mandar_depois`): o PDF que mudou, ou que não deu para postar, no turno do cliente, vira uma volta
# do agente (`Operate::CoberturaLidaJob`), que manda o arquivo ou diz que a equipe manda. O cliente não fica esperando.
class Autonomia::Agents::Tools::Native::SegurosDoCliente::EntregaDaApolice
  TIPO_DO_CARTAO = 'apolice_do_cliente'.freeze
  CHAVE = 'autonomia_apolice_do_cliente'.freeze
  CHAVE_DO_BLOB = 'autonomia_apolice_do_cliente_blob'.freeze
  # Na nota da equipe: a mensagem com o PDF, que saiu na conversa do WhatsApp.
  CHAVE_NO_WHATSAPP = 'autonomia_apolice_no_whatsapp'.freeze
  POSICAO = 'antes'.freeze
  HA_POUCO = 10.minutes
  # Entre o PDF entrar na conversa e aparecer no celular dele: quem escreveu nesse intervalo ainda não o tinha visto.
  AINDA_SAINDO = Autonomia::Agents::Operate::SaidaDaMensagem::ESPERA_SEM_SINAL
  # O oficial, e o por QR Code, que é um canal de API.
  DE_WHATSAPP = %w[Channel::Whatsapp Channel::Api].freeze
  DE_NOVO = 'de_novo'.freeze
  SEPARADOR = ':'.freeze
  # O PDF foi trocado entre a conferência e o envio.
  PdfMudou = Class.new(ActiveRecord::ActiveRecordError)
  # O WhatsApp do segurado deixou de servir nesse intervalo.
  SemWhatsapp = Class.new(ActiveRecord::ActiveRecordError)

  class << self
    # A chave é o seguro e o arquivo: chamada duas vezes no turno, marca um cartão só.
    # de_novo: o id da mensagem em que ele pediu outra vez; true quando não há mensagem (na ligação).
    def cartao(apolice, de_novo: false)
      reenvio = [DE_NOVO, (de_novo if de_novo.is_a?(Integer))] if de_novo
      { 'tipo' => TIPO_DO_CARTAO, 'chave' => [apolice.id, apolice.pdf.blob_id, *reenvio].compact.join(SEPARADOR),
        'rich_message' => nil, 'posicao' => POSICAO }
    end

    def cartao?(cartao) = cartao.to_h['tipo'] == TIPO_DO_CARTAO

    # O PDF deste seguro já vai nesta resposta.
    def marcada?(delivery, apolice)
      delivery.cartoes.any? { |cartao| cartao?(cartao) && partes(cartao).first(2) == partes(cartao(apolice)).first(2) }
    end

    # Neste momento, o PDF pode ir para quem está nesta conversa.
    def pode_sair?(apolice, conversation) = motivo_para_nao_postar(cartao(apolice, de_novo: true), conversation).nil?

    # O PDF sai aqui, ou só no WhatsApp do segurado?
    def vai_nesta_conversa?(conversation) = Carteira::NumeroDaConversa.whatsapp?(conversation)

    # -> a conversa em que o PDF sai, ou nil. Vale para quem já é dono do seguro (`dele?`).
    def onde(apolice, conversation)
      return conversation if vai_nesta_conversa?(conversation)
      return if apolice.contact_id.nil?

      no_whatsapp(apolice).find { |outra| Carteira::ClienteDoNumero.da_conversa(outra)&.dono_de?(apolice) }
    end

    # O seguro do cartão, só da conta da conversa. O nome é o do contrato das entregas `antes`.
    def cotacao_do(cartao, conversation)
      Carteira::Apolice.find_by(id: partes(cartao).first.to_i, account_id: conversation.account_id)
    end

    # -> nil quando o cartão pode sair; senão o motivo do descarte.
    def motivo_para_nao_postar(cartao, conversation)
      apolice = cotacao_do(cartao, conversation)
      return 'apolice_sumiu' if apolice.nil?
      return 'pdf_mudou' unless o_mesmo_pdf?(cartao, apolice)
      return 'nao_e_dele' unless dele?(apolice, conversation)

      destino = onde(apolice, conversation)
      return 'sem_whatsapp' if destino.nil?

      'ja_saiu' if enviada_ha_pouco?(conversation, apolice, de_novo: de_novo(cartao), destino: destino)
    end

    # O PDF que saiu responde a este pedido? de_novo: como em `cartao`. No reenvio, só o que ele ainda não tinha visto quando escreveu, e
    # a mensagem dele pode ser de outro canal. destino: o de `onde`, quando quem chama já o tem.
    def enviada_ha_pouco?(conversation, apolice, de_novo: false, destino: onde(apolice, conversation))
      return false if destino.nil?
      return enviadas(destino, apolice, HA_POUCO.ago).any? unless de_novo

      escrita_em = Message.where(account_id: conversation.account_id, id: de_novo).pick(:created_at) if de_novo.is_a?(Integer)
      escrita_em.present? && enviadas(destino, apolice, escrita_em - AINDA_SAINDO).any?
    end

    # mensagem: a do cartão nesta conversa. -> a que levou o PDF: a própria, ou a do WhatsApp que a nota aponta.
    def que_levou(mensagem)
      id = mensagem&.content_attributes.to_h[CHAVE_NO_WHATSAPP]
      id ? Message.find_by(id: id, account_id: mensagem.account_id) || mensagem : mensagem
    end

    # Por escrito, no meio de uma ligação (Voz::CartoesNaLigacao).
    def saiu_na_ligacao?(conversation, apolice, desde)
      na_ligacao = Autonomia::Agents::Voz::Ferramentas::MARCA_DO_ENVIO
      enviadas(conversation, apolice, desde).any? { |mensagem| mensagem.content_attributes.to_h.key?(na_ligacao) }
    end

    # agente e mensagem: os ids do agente e da mensagem do cliente, a do turno que ficou devendo.
    def mandar_depois(cartao, conversation, agente:, mensagem:)
      assunto = Carteira::Coberturas::PDF
      pedido = { 'agente' => agente, 'apolice' => partes(cartao).first.to_i, 'pedida_em' => Time.current.to_i, 'assunto' => assunto,
                 'mensagem' => mensagem, 'de_novo' => de_novo(cartao) }.compact
      job = Autonomia::Agents::Operate::CoberturaLidaJob
      job.set(wait: job::ESPERA).perform_later(conversation.id, pedido)
      Autonomia::Agents::Tools::EventoDaCobertura.new(apolice_id: pedido['apolice'], apolice: nil, pedida_em: pedido['pedida_em'],
                                                      lida: false, assunto: assunto).prometida!(conversation)
    end

    private

    # As conversas do segurado em que o PDF pode sair agora, da mais recente para trás, uma por WhatsApp dele: saber de quem ele é pode
    # custar uma pergunta ao motor (Carteira::NumeroDaConversa).
    def no_whatsapp(apolice)
      dele = Conversation.where(account_id: apolice.account_id, contact_id: apolice.contact_id, assignee_id: nil)
                         .joins(:inbox).where(inboxes: { channel_type: DE_WHATSAPP }).order(last_activity_at: :desc)
      dele.lazy.select { |outra| vai_nesta_conversa?(outra) && outra.can_reply_automatically? }.uniq(&:contact_inbox_id)
    end

    def o_mesmo_pdf?(cartao, apolice)
      Carteira::Coberturas.pdf_reconhecido?(apolice) && apolice.pdf.blob_id.to_s == partes(cartao)[1]
    end

    # O `LIKE` é a peneira; quem decide é o atributo.
    def enviadas(conversation, apolice, desde)
      conversation.messages.outgoing.where(sender_type: 'AgentBot', private: false, created_at: desde..)
                  .where('content_attributes::text LIKE ?', "%#{CHAVE_DO_BLOB}%")
                  .select { |mensagem| !mensagem.failed? && mensagem.content_attributes.to_h[CHAVE_DO_BLOB].to_s == apolice.pdf.blob_id.to_s }
    end

    def dele?(apolice, conversation)
      seguros = Carteira::ClienteDoNumero.da_conversa(conversation)&.seguros
      seguros.present? && seguros.exists?(id: apolice.id)
    end

    def partes(cartao) = cartao.to_h['chave'].to_s.split(SEPARADOR)

    # O `de_novo` com que o cartão foi feito, ou nil.
    def de_novo(cartao)
      _apolice, _blob, marca, mensagem = partes(cartao)
      (mensagem&.to_i || true) if marca == DE_NOVO
    end
  end

  # `cotacao`: o seguro (`cotacao_do`). `atributos`: o que o cartão grava na mensagem. Quem chama já tem o lock da conversa e já
  # conferiu que o cartão não saiu e que pode sair (`CartoesAntesDaFala`).
  def initialize(conversation:, cotacao:, sender_id:, atributos:)
    @conversation = conversation
    @apolice = cotacao
    @sender_id = sender_id
    @atributos = atributos
  end

  # -> a mensagem com o PDF. Erro sobe para quem chama, que registra e deixa a resposta seguir. A conferência e o arquivo são do mesmo
  # seguro carregado: o PDF que a corretora trocou neste meio-tempo não foi lido, e não sai. O que sai no WhatsApp do segurado deixa nesta
  # conversa uma nota com o token do cartão, que aponta a mensagem de lá: é por ela que se sabe se ele chegou (`que_levou`).
  def postar!
    raise PdfMudou unless Carteira::Coberturas.pdf_reconhecido?(@apolice)

    com_pessoa = @conversation.assignee_id.present?
    destino = com_pessoa ? @conversation : self.class.onde(@apolice, @conversation)
    raise SemWhatsapp if destino.nil?
    return postar_o_pdf(destino, @atributos, privada: com_pessoa) if destino == @conversation
    # O WhatsApp dele passa a ter o seguro (Carteira::CorteDoHistorico). Sem essa data guardada, ele não sai.
    raise SemWhatsapp unless Carteira::Confirmacao.mostrou?(destino.contact_inbox, destino.account)

    enviada = postar_o_pdf(destino, @atributos.except(Autonomia::Agents::Operate::CartoesDoTurno::TOKEN), privada: false)
    anotar(enviada)
  end

  private

  def postar_o_pdf(conversa, atributos, privada:)
    blob = @apolice.pdf.blob
    Messages::MessageBuilder.new(
      nil, conversa,
      ActionController::Parameters.new(
        content: nil, attachments: [blob.signed_id], message_type: 'outgoing', sender_type: 'AgentBot', sender_id: @sender_id,
        private: privada, content_attributes: atributos.merge(CHAVE => @apolice.id, CHAVE_DO_BLOB => blob.id)
      )
    ).perform
  end

  # Só a equipe lê.
  def anotar(enviada)
    nota = I18n.with_locale(@conversation.account.locale) { I18n.t('carteira.agente.pdf_no_whatsapp') }
    Messages::MessageBuilder.new(
      nil, @conversation,
      ActionController::Parameters.new(
        content: nota, message_type: 'outgoing', sender_type: 'AgentBot', sender_id: @sender_id, private: true,
        content_attributes: @atributos.merge(CHAVE_NO_WHATSAPP => enviada.id)
      )
    ).perform
  end
end
