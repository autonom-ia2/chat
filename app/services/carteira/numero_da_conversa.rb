# De que WhatsApp é a conversa (#4147): o que deixa Carteira::ClienteDoNumero mostrar um seguro sem mostrá-lo a outra pessoa.
#
# - WhatsApp oficial: o número que a Meta entregou está no vínculo, e é para ele que a resposta vai.
# - WhatsApp por QR Code: o vínculo não traz número, e a mensagem também não. Vale PARA ONDE A RESPOSTA VAI: o endereço guardado na
#   ficha, que é o que o conector usa para mandar (Waha::ContactChatId). Quem quer que tenha escrito, só o dono daquele número lê.
# - Na ligação por QR Code, quem ouve é quem ligou: o motor diz quem é, e tem de ser o mesmo número da conversa.
#
# - Instagram, Messenger, site e e-mail: não há número, e quem responde é Carteira::PessoaDoCanal, com os mesmos métodos.
#
# Fora daqui (`da` devolve nil, e a equipe responde): o grupo; a ficha sem endereço; e a que tem dois vínculos nesta caixa, que veio
# da junção de duas: as conversas são de dois números, e o endereço guardado é de um só.
class Carteira::NumeroDaConversa
  C_US = '@c.us'.freeze
  LID = Waha::ContactChatId::LID_SUFFIX
  PRAZO = { timeout: 5, max_retries: 0 }.freeze
  # Em `additional_attributes` da ficha: quando ela passou para outro WhatsApp (época, em segundos).
  TROCOU_EM = 'carteira_whatsapp_trocou_em'.freeze
  # O mesmo, para o e-mail da ficha (Carteira::CorteDoHistorico).
  EMAIL_TROCOU_EM = 'carteira_email_trocou_em'.freeze

  # telefone: só os dígitos, ou nil quando o WhatsApp esconde o número. chave: o que prende a confirmação ao número onde o vínculo não
  # o prende (Carteira::Confirmacao#numero); nil no WhatsApp oficial. desde: desde quando a ficha é deste número; nil se nunca trocou
  # (ou se trocou antes de isto existir).
  attr_reader :telefone, :chave, :desde

  class << self
    # Dá para saber de quem é a conversa? Sem perguntar nada ao WhatsApp: decide se a consulta aparece.
    def conhecido?(conversation)
      whatsapp?(conversation) || Carteira::PessoaDoCanal.da(conversation).present?
    end

    # É um WhatsApp, e se sabe o número?
    def whatsapp?(conversation) = oficial?(conversation) || pelo_qr_code?(conversation)

    # -> o número (ou a pessoa do canal sem número), ou nil. ligacao: a ligação (Call) em que a resposta vai ser falada.
    def da(conversation, ligacao: nil)
      return do_vinculo(conversation.contact_inbox) if oficial?(conversation)
      return (Carteira::PessoaDoCanal.da(conversation) if ligacao.nil?) unless pelo_qr_code?(conversation)

      endereco = endereco(conversation.contact)
      numero = new(telefone: telefone(conversation.inbox, endereco), endereco: endereco, desde: trocou_em(conversation.contact))
      numero if ligacao.nil? || numero.de?(quem_ligou(conversation.inbox, ligacao))
    end

    # Para onde a resposta vai agora, sem perguntar nada ao WhatsApp (Operate::DestinoDoSeguro). Vale com a conversa relida.
    def destino(conversation)
      return conversation.contact_inbox.source_id if oficial?(conversation)
      return endereco(conversation.contact) if pelo_qr_code?(conversation)

      Carteira::PessoaDoCanal.da(conversation)&.chave
    end

    # A conversa passou a ser de outra pessoa depois de `quando`: outro WhatsApp, por QR Code, ou outro e-mail. No oficial, no Instagram, no
    # Messenger e no site, ela é sempre do mesmo vínculo. Vale com a conversa relida.
    def trocou_depois_de?(conversation, quando)
      marca = if conversation.inbox.email?
                EMAIL_TROCOU_EM
              elsif conversation.inbox.channel.try(:waha_provider?)
                TROCOU_EM
              end
      marca.present? && conversation.contact.additional_attributes.to_h[marca].to_f > quando.to_f
    end

    def do_vinculo(contact_inbox) = new(telefone: contact_inbox.source_id)

    # No mesmo save da troca: a corretora mudou o telefone (Waha::TelefoneNovo tira o endereço) ou o e-mail, ou o conector gravou outro
    # endereço.
    def marcar_troca(contact)
      novas = trocas([contact.custom_attributes_in_database, contact.email_in_database], [contact.custom_attributes, contact.email])
      contact.additional_attributes = contact.additional_attributes.to_h.merge(novas) if novas.any?
    end

    # O vínculo que passa para uma ficha com outro WhatsApp ou outro e-mail; a que não tem um deles fica com o que veio. Numa instrução só,
    # no banco: não é mudança da ficha, e a junção (ContactMergeAction) a relê, travada, antes de gravar.
    def marcar_mudanca_de_ficha(contact_inbox)
      ficha = contact_inbox.contact
      atributos, email = Contact.where(id: contact_inbox.contact_id_in_database).pick(:custom_attributes, :email)
      agora = Waha::ContactChatId.todos(ficha&.custom_attributes).any? ? ficha.custom_attributes : atributos
      novas = trocas([atributos, email], [agora, ficha&.email.presence || email])
      return if novas.empty?

      Contact.where(id: contact_inbox.contact_id).update_all( # rubocop:disable Rails/SkipsModelValidations
        ["additional_attributes = COALESCE(additional_attributes, '{}'::jsonb) || ?::jsonb", novas.to_json]
      )
    end

    # Os atributos a gravar, com a troca mais nova: quem leu a ficha antes dela gravaria sem a marca (TelefoneDeclarado.preservar).
    def manter_troca(atributos, guardados)
      [TROCOU_EM, EMAIL_TROCOU_EM].reduce(atributos) do |mantidos, marca|
        trocou = [atributos, guardados].filter_map { |dados| dados[marca] }.max_by(&:to_f)
        trocou ? mantidos.merge(marca => trocou) : mantidos
      end
    end

    private

    # { marca => agora } do que mudou entre um [custom_attributes, email] e outro. O mesmo WhatsApp que passa do número para o código dele
    # (`@lid`), ou volta, já estava guardado: não é troca. Nem o e-mail que só mudou de maiúsculas.
    def trocas((atributos, email), (atributos_novos, email_novo))
      antes = Waha::ContactChatId.todos(atributos)
      marcas = []
      marcas << TROCOU_EM if antes.any? && antes.exclude?(Waha::ContactChatId.todos(atributos_novos).first)
      marcas << EMAIL_TROCOU_EM if email.present? && !email.casecmp?(email_novo.to_s)
      marcas.index_with(Time.current.to_f)
    end

    def oficial?(conversation) = Autonomia::Agents::Operate::RitmoDoCanal.whatsapp_oficial?(conversation)

    def pelo_qr_code?(conversation)
      return false unless conversation&.inbox&.channel.try(:waha_provider?)

      endereco(conversation.contact).to_s.end_with?(C_US, LID) &&
        ContactInbox.where(contact_id: conversation.contact_id, inbox_id: conversation.inbox_id).one?
    end

    def endereco(contact) = Waha::ContactChatId.todos(contact.custom_attributes).first

    def trocou_em(contact)
      epoca = contact.additional_attributes.to_h[TROCOU_EM]
      Time.zone.at(epoca.to_f) if epoca.present?
    end

    def telefone(inbox, endereco) = Waha::Ligacoes::LinhaDoHibrido.telefone(inbox, endereco)

    def quem_ligou(inbox, ligacao)
      endereco = Waha::Ligacoes::Motor.new(inbox).ligacao(ligacao.provider_call_id, **PRAZO).to_h['from']
      new(telefone: telefone(inbox, endereco), endereco: endereco) if endereco.present?
    rescue Waha::Client::Error => e
      Rails.logger.warn("[carteira] sem saber quem ligou call=#{ligacao.id} #{e.class}")
      nil
    end
  end

  def initialize(telefone:, endereco: nil, desde: nil)
    @desde = desde
    @telefone = telefone.presence
    @endereco = endereco
    @chave = (@telefone || endereco if endereco)
  end

  # Com e sem o nono dígito, como o WhatsApp manda o número brasileiro. numero: '+5511912345678'.
  def e_o?(numero)
    telefone.present? && numero.present? && Crm::BookingV2::PhoneLookup.candidates("+#{telefone}").include?(numero)
  end

  # O que é diferente onde não há número (Carteira::PessoaDoCanal).
  def erros_por_cpf? = false
  def venceu?(_confirmada_em) = false
  def disse?(_mensagem) = true

  def de?(outro)
    return false if outro.nil?

    outro.chave == chave || e_o?("+#{outro.telefone}")
  end
end
