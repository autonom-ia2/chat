# Quem está numa conversa em que não há número (#4147): Instagram, Messenger, site e e-mail. Nenhum deles diz quem é a pessoa, e por isso
# a ficha não basta: ela diz o CPF e mais um dado, uma vez, e fica reconhecida (Carteira::ClienteDoNumero, jeito 2). O que muda em cada um
# é para onde a resposta vai, que é a quem a confirmação serve (`chave`):
#
# - Instagram e Messenger: a conta da pessoa, que é o vínculo. A Meta manda para o vínculo que a ficha tem nesta caixa; com dois (duas
#   fichas juntadas), a resposta de um sairia para o outro, e a equipe responde.
# - E-mail: o endereço da ficha, que é para onde a resposta sai, sem cópia. Só conta o que veio dele: numa conversa por e-mail escreve
#   também quem estava copiado.
# - Site: a conversa, por NO_SITE. O computador pode ser de outra pessoa, e o navegador é o mesmo.
#
# Fora daqui a equipe responde: atrás de um canal de API pode haver um grupo. Tem os mesmos métodos de Carteira::NumeroDaConversa.
class Carteira::PessoaDoCanal
  DA_META = %w[Channel::Instagram Channel::FacebookPage].freeze
  SITE = 'Channel::WebWidget'.freeze
  EMAIL = 'Channel::Email'.freeze
  CANAIS = [*DA_META, SITE, EMAIL].freeze
  NO_SITE = 1.day

  # chave: a quem a confirmação serve (Carteira::Confirmacao#numero). desde: desde quando o que foi dito é desta pessoa; nil vale o de há
  # pouco.
  attr_reader :chave, :desde

  # -> a pessoa, ou nil quando não dá para saber a quem a resposta chega.
  def self.da(conversation)
    return unless CANAIS.include?(conversation&.inbox&.channel_type)

    pessoa = new(conversation)
    pessoa if pessoa.chave
  end

  def initialize(conversation)
    @conversation = conversation
    @canal = conversation.inbox.channel_type
    @chave = a_quem_serve
    @desde = conversation.contact_inbox&.created_at unless @canal == SITE
  end

  # Não há telefone: nenhuma ficha é dela só por escrever daqui.
  def e_o?(_numero) = false

  # Quem abre outra conversa não ganha tentativas novas para o mesmo CPF (Carteira::ErrosDoCpf).
  def erros_por_cpf? = true

  def venceu?(confirmada_em) = @canal == SITE && confirmada_em < NO_SITE.ago

  def disse?(mensagem)
    case @canal
    when SITE then mensagem.conversation_id == @conversation.id
    when EMAIL then remetentes(mensagem).include?(@chave)
    else true
    end
  end

  private

  def a_quem_serve
    case @canal
    when SITE then "conversa:#{@conversation.id}"
    when EMAIL then @conversation.contact&.email.presence&.downcase
    else conta_na_meta
    end
  end

  def conta_na_meta
    da_ficha = ContactInbox.where(contact_id: @conversation.contact_id, inbox_id: @conversation.inbox_id).pluck(:source_id)
    da_ficha.first if da_ficha == [@conversation.contact_inbox&.source_id]
  end

  # Os mesmos de que sai a ficha de quem escreve (MailPresenter#original_sender).
  def remetentes(mensagem)
    email = mensagem.content_attributes.to_h.with_indifferent_access[:email].to_h
    [Array(email['from']).first, email['headers'].to_h['x-original-sender']].compact_blank.map(&:downcase)
  end
end
