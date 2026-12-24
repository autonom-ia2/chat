# O cliente que confirmou quem é, pelo número de onde escreve (#4030): depois disso o agente responde sobre os seguros dele
# sem pedir o CPF de novo. É do vínculo do número com a caixa (ContactInbox), não da ficha: duas fichas juntadas levam os
# dois números para a mesma pessoa, e a confirmação de um não vale para o outro. Quem grava é Carteira::ClienteDoNumero.
#
# `documento` é o CPF confirmado, na forma de comparação (Relacionamentos::NumeroDeDocumento#canonico), cifrado como em
# Relacionamentos::Documento. `numero` é para quem ela vale, onde o vínculo não basta (#4147): o número, no WhatsApp por QR Code
# (Carteira::NumeroDaConversa#chave), e o que faz as vezes dele nos canais sem número (Carteira::PessoaDoCanal#chave). Nunca aparece
# em `inspect`, no JSON do model nem em mensagem de erro.
# `consultada_em` é a data da primeira vez que o agente mostrou seguro neste vínculo, com ou sem CPF (Carteira::CorteDoHistorico). A linha
# que só tem ela, sem `documento`, não é confirmação.
class Carteira::Confirmacao < ApplicationRecord
  self.table_name = 'carteira_confirmacoes'

  # TODO: Remove guard once encryption keys become mandatory (target 3-4 releases out).
  encrypts :documento, deterministic: true if Chatwoot.encryption_configured?
  self.filter_attributes += %i[documento numero]

  belongs_to :account
  belongs_to :contact_inbox

  validate :numero_da_conta, if: :will_save_change_to_contact_inbox_id?

  # Depois do commit: quem posta trava a conversa antes desta linha. É a garantia de `outra_pessoa!`, para dois CPFs ao mesmo tempo.
  after_update_commit(if: -> { saved_change_to_documento? && documento_before_last_save.present? }) do
    Carteira::CopiaPorEmail.outra_pessoa!(contact_inbox, confirmada_em_before_last_save)
  end

  # Antes de o CPF novo valer, e sem a trava desta linha: quem lê o novo já encontra a conversa marcada.
  def self.outra_pessoa!(contact_inbox, documento)
    guardada = find_by(contact_inbox_id: contact_inbox.id)
    return if guardada&.documento.nil? || guardada.documento == documento

    Carteira::CopiaPorEmail.outra_pessoa!(contact_inbox, guardada.confirmada_em)
  end

  # Antes de o seguro sair (Carteira::ClienteDoNumero#seguros): é dela que Carteira::CorteDoHistorico parte. -> a data está guardada?
  def self.mostrou?(contact_inbox, account)
    return true if exists?(['contact_inbox_id = ? AND consultada_em IS NOT NULL', contact_inbox.id])

    guardada = create_or_find_by!(contact_inbox_id: contact_inbox.id) { |nova| nova.account_id = account.id }
    guardada.with_lock { guardada.update!(consultada_em: guardada.consultada_em || Time.current) }
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.error("[carteira] a data da consulta não foi guardada contact_inbox=#{contact_inbox.id} #{e.class}")
    false
  end

  def serializable_hash(options = nil)
    super.except('documento', 'numero')
  end

  private

  # O banco só confere que o vínculo existe, não de que conta ele é.
  def numero_da_conta
    errors.add(:contact_inbox, :invalid) if contact_inbox && contact_inbox.inbox.account_id != account_id
  end
end
