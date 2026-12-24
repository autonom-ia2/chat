# O cliente que confirmou quem é, pelo número de onde escreve (#4030): depois disso o agente responde sobre os seguros dele
# sem pedir o CPF de novo. É do vínculo do número com a caixa (ContactInbox), não da ficha: duas fichas juntadas levam os
# dois números para a mesma pessoa, e a confirmação de um não vale para o outro. Quem grava é Carteira::ClienteDoNumero.
#
# `documento` é o CPF confirmado, na forma de comparação (Relacionamentos::NumeroDeDocumento#canonico), cifrado como em
# Relacionamentos::Documento. `numero` é para quem ela vale, onde o vínculo não basta (#4147): o número, no WhatsApp por QR Code
# (Carteira::NumeroDaConversa#chave), e o que faz as vezes dele nos canais sem número (Carteira::PessoaDoCanal#chave). Nunca aparece
# em `inspect`, no JSON do model nem em mensagem de erro.
class Carteira::Confirmacao < ApplicationRecord
  self.table_name = 'carteira_confirmacoes'

  # TODO: Remove guard once encryption keys become mandatory (target 3-4 releases out).
  encrypts :documento, deterministic: true if Chatwoot.encryption_configured?
  self.filter_attributes += %i[documento numero]

  belongs_to :account
  belongs_to :contact_inbox

  validate :numero_da_conta, if: :will_save_change_to_contact_inbox_id?

  def serializable_hash(options = nil)
    super.except('documento', 'numero')
  end

  private

  # O banco só confere que o vínculo existe, não de que conta ele é.
  def numero_da_conta
    errors.add(:contact_inbox, :invalid) if contact_inbox && contact_inbox.inbox.account_id != account_id
  end
end
