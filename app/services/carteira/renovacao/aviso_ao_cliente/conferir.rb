# O lembrete saiu mesmo? (#4143) A rotina confere antes de mandar os próximos:
# - o passo que ficou sem o id da mensagem (o processo caiu no meio): achada a mensagem na conversa, ganha o id; sem ela, o
#   passo sai, e o lembrete volta a poder sair;
# - a mensagem que o WhatsApp recusou depois: o passo passa a dizer que o lembrete não chegou. Ele não sai de novo; o próximo
#   momento é outra chance.
class Carteira::Renovacao::AvisoAoCliente::Conferir
  Aviso = Carteira::Renovacao::AvisoAoCliente
  PRAZO = 10.minutes
  RECUSA = 3.days

  def self.anotar(passo, mensagem)
    passo.update!(valores: passo.valores.merge('mensagem_id' => mensagem.id))
  end

  def initialize(account)
    @account = account
  end

  def call
    enviados.where("carteira_apolice_eventos.valores->>'mensagem_id' IS NULL").where(quando: ...PRAZO.ago).find_each { |passo| acertar(passo) }
    marcar_as_recusadas
  end

  private

  def enviados
    Carteira::ApoliceEvento.where(tipo: Aviso::ENVIADO, apolice_id: Carteira::Apolice.where(account_id: @account.id).select(:id))
  end

  def acertar(passo)
    mensagem = do_passo(passo)
    mensagem ? self.class.anotar(passo, mensagem) : passo.destroy!
  end

  def do_passo(passo)
    Message.outgoing.where(account_id: @account.id, created_at: passo.quando..).joins(:conversation)
           .where(conversations: { contact_id: passo.apolice.contact_id })
           .detect { |mensagem| mensagem.content_attributes.to_h.dig(Aviso::MARCA, 'passos').to_a.include?(passo.id) }
  end

  def marcar_as_recusadas
    recentes = enviados.where(quando: RECUSA.ago..).select { |passo| passo.valores['mensagem_id'] }
    recusadas = Message.failed.where(account_id: @account.id, id: recentes.map { |passo| passo.valores['mensagem_id'] }).ids
    recentes.each { |passo| passo.update!(tipo: Aviso::NAO_SAIU) if recusadas.include?(passo.valores['mensagem_id']) }
  end
end
