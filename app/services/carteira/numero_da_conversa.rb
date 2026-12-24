# De que WhatsApp é a conversa (#4147): o que deixa Carteira::ClienteDoNumero mostrar um seguro sem mostrá-lo a outra pessoa.
#
# - WhatsApp oficial: o número que a Meta entregou está no vínculo, e é para ele que a resposta vai.
# - WhatsApp por QR Code: o vínculo não traz número, e a mensagem também não. Vale PARA ONDE A RESPOSTA VAI: o endereço guardado na
#   ficha, que é o que o conector usa para mandar (Waha::ContactChatId). Quem quer que tenha escrito, só o dono daquele número lê.
# - Na ligação por QR Code, quem ouve é quem ligou: o motor diz quem é, e tem de ser o mesmo número da conversa.
#
# Fora daqui (`da` devolve nil, e a equipe responde): o grupo; a ficha sem endereço; e a que tem dois vínculos nesta caixa, que veio
# da junção de duas: as conversas são de dois números, e o endereço guardado é de um só.
class Carteira::NumeroDaConversa
  C_US = '@c.us'.freeze
  LID = Waha::ContactChatId::LID_SUFFIX
  PRAZO = { timeout: 5, max_retries: 0 }.freeze

  # telefone: só os dígitos, ou nil quando o WhatsApp esconde o número. chave: o que prende a confirmação ao número onde o vínculo não
  # o prende (Carteira::Confirmacao#numero); nil no WhatsApp oficial.
  attr_reader :telefone, :chave

  class << self
    # Dá para saber de quem é a conversa? Sem perguntar nada ao WhatsApp: decide se a consulta aparece.
    def conhecido?(conversation)
      oficial?(conversation) || pelo_qr_code?(conversation)
    end

    # -> o número, ou nil. ligacao: a ligação (Call) em que a resposta vai ser falada.
    def da(conversation, ligacao: nil)
      return do_vinculo(conversation.contact_inbox) if oficial?(conversation)
      return unless pelo_qr_code?(conversation)

      endereco = endereco(conversation.contact)
      numero = new(telefone: telefone(conversation.inbox, endereco), endereco: endereco)
      numero if ligacao.nil? || numero.de?(quem_ligou(conversation.inbox, ligacao))
    end

    def do_vinculo(contact_inbox) = new(telefone: contact_inbox.source_id)

    private

    def oficial?(conversation) = Autonomia::Agents::Operate::RitmoDoCanal.whatsapp_oficial?(conversation)

    def pelo_qr_code?(conversation)
      return false unless conversation&.inbox&.channel.try(:waha_provider?)

      endereco(conversation.contact).to_s.end_with?(C_US, LID) &&
        ContactInbox.where(contact_id: conversation.contact_id, inbox_id: conversation.inbox_id).one?
    end

    # Na mesma ordem do conector.
    def endereco(contact)
      Waha::ContactChatId.values(contact, :chat_id, :jid).first || contact.custom_attributes.to_h[Waha::ContactChatId::LID].presence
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

  def initialize(telefone:, endereco: nil)
    @telefone = telefone.presence
    @endereco = endereco
    @chave = (@telefone || endereco if endereco)
  end

  # Com e sem o nono dígito, como o WhatsApp manda o número brasileiro. numero: '+5511912345678'.
  def e_o?(numero)
    telefone.present? && numero.present? && Crm::BookingV2::PhoneLookup.candidates("+#{telefone}").include?(numero)
  end

  def de?(outro)
    return false if outro.nil?

    outro.chave == chave || e_o?("+#{outro.telefone}")
  end
end
