# #3595: passa as conexões do WhatsApp para outro administrador, ou para a chave nova da mesma pessoa (Waha::Conexoes::DonoDaChave).
# Motor fora do ar ou gravação não confirmada: tenta de novo, e só as caixas que ainda apontam a pessoa antiga são refeitas.
class Waha::Conexoes::DonoDaChaveJob < ApplicationJob
  queue_as :high

  retry_on Waha::Client::Error, Waha::Conexoes::DonoDaChave::NaoConfirmado, wait: :polynomially_longer, attempts: 6

  # passar: `user_id` deixou de ser administrador de `account_id` ou saiu dela. renovar: `user_id` gerou uma chave nova.
  def perform(acao, user_id, account_id: nil, quem_pediu_id: nil)
    case acao
    when 'passar'
      account = Account.find_by(id: account_id)
      Waha::Conexoes::DonoDaChave.new(account).passar!(de: user_id, quem_pediu: quem_pediu_id) if account
    when 'renovar'
      dono = User.find_by(id: user_id)
      dono&.accounts&.each { |conta| Waha::Conexoes::DonoDaChave.new(conta).renovar!(dono) }
    end
  end
end
