# Quem é membro da caixa pode reconectar o WhatsApp dela (#3326), e só isso: criar, apagar, configurar e trocar o número
# continuam de quem gerencia. Vale para a caixa WAHA que já funcionou, com um número que dê para conferir.
#
# Liberação por conta, sem deploy de código:
#   WAHA_RECONEXAO_DO_MEMBRO_CONTAS — ids das contas separados por vírgula. Vazio = nenhuma. "all" = todas.
class Waha::Conexoes::RegraDoMembro
  VARIAVEL = 'WAHA_RECONEXAO_DO_MEMBRO_CONTAS'.freeze
  TODAS = 'all'.freeze

  def self.liberada?(account_id)
    contas = ENV.fetch(VARIAVEL, '').split(',').map(&:strip)
    contas.include?(TODAS) || contas.include?(account_id.to_s)
  end

  def initialize(inbox, user)
    @inbox = inbox
    @user = user
  end

  def pode?
    self.class.liberada?(@inbox.account_id) && membro? && da_para_conferir? && ja_funcionou?
  end

  private

  # O número da caixa é conhecido, e o conector dela é o único na sessão: o de outra caixa continuaria ligado enquanto o número
  # não é conferido.
  def da_para_conferir?
    Waha::NumeroDoCelular.de(canal).present? && canal.additional_attributes['app_id'].present? &&
      !Waha::Conexoes::NumeroTrocado.trocado?(@inbox.id) && Waha::Conexoes::MesmaSessao.outras(@inbox).none?
  end

  def canal
    @inbox.channel
  end

  # Só o vínculo com a caixa conta. Ver a caixa por outro caminho (administrador, `inbox_view`) não dá nada aqui.
  def membro?
    @user.is_a?(User) && InboxMember.exists?(inbox_id: @inbox.id, user_id: @user.id)
  end

  # Já foi vista conectada, ou já recebeu mensagem de cliente. A conversa técnica do conector não conta: ela existe desde o
  # primeiro QR Code.
  def ja_funcionou?
    Waha::Conexao.where(inbox_id: @inbox.id).where.not(conectada_em: nil).exists? || recebeu_mensagem?
  end

  def recebeu_mensagem?
    conversas = Conversation.where(inbox_id: @inbox.id).fora_da_integracao_whatsapp
    Message.where(inbox_id: @inbox.id, conversation_id: conversas.select(:id)).incoming.reorder(nil).exists?
  end
end
