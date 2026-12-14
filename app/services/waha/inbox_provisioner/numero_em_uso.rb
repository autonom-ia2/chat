# A sessão que já existe no motor pode ser reaproveitada pela caixa? Só a provadamente nossa e desta conta (Waha::InboxProvisioner::
# SessionApps.ours?) e, desde a #3407 (frente D), a sobra deste painel de uma caixa que não existe mais, de qualquer conta: ninguém
# mais usa o número. Caixa viva de outra conta, ou sessão sem conector deste painel, não é tocada, e o erro diz qual dos dois.
module Waha::InboxProvisioner::NumeroEmUso
  module_function

  # Diz se a sessão precisa nascer de novo: a sobra de outra conta não traz o WhatsApp logado dela para esta conta.
  def conferir!(apps, phone:, account:, inbox:, config:)
    return false if Waha::InboxProvisioner::SessionApps.ours?(apps, account: account, config: config)

    dono = Waha::Conexoes::DonoDoNumero.new(phone, account: account, config: config).dono(apps, menos: inbox)
    return de_outra_conta?(apps, account) if dono.caso == :sobra

    raise Waha::InboxProvisioner::Error, dono.caso == :outra_conta ? 'phone_in_another_account' : 'phone_in_use_outside'
  end

  def de_outra_conta?(apps, account)
    Array(apps).any? { |app| app['app'] == 'chatwoot' && app['config'].to_h['accountId'].to_s != account.id.to_s }
  end
end
