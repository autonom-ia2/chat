# O e-mail à equipe quando a conexão de Cotação com o Aggilizador cai por causa nossa, e o de quando ela volta
# (#3736). Quem decide mandar, e só uma vez por queda, é `Autonomia::Insurance::Connections::AvisoAoSuporte`.
#
# Leva só o que a equipe precisa para começar: a conta, a causa (o código que o adapter classificou, de lista
# fechada) e desde quando. Nunca o login nem a senha da corretora, nem o texto que o portal devolveu.
class AdministratorNotifications::CotacaoConexaoMailer < AdministratorNotifications::BaseMailer
  CHAVES = %w[assunto titulo conta causa desde o_que_fazer botao super_admin rodape].freeze

  def caiu(conta, aviso)
    avisar(conta, aviso, 'caiu')
  end

  def voltou(conta, aviso)
    avisar(conta, aviso, 'voltou')
  end

  private

  def avisar(conta, aviso, tipo)
    destino = ::Autonomia::Insurance::Connections::AvisoAoSuporte.destino
    return if destino.blank?

    meta = textos(conta, aviso, tipo)
    url = "#{frontend_url}/app/accounts/#{conta.id}/autonomia/insurance/connections"
    send_notification(meta['assunto'], to: destino, action_url: url, meta: meta)
  end

  def textos(conta, aviso, tipo)
    valores = { conta: conta.name, id: conta.id, causa: aviso['causa'], desde: quando(conta, aviso['fora_desde']) }
    CHAVES.index_with { |chave| I18n.t("autonomia.insurance.aviso_ao_suporte.#{tipo}.#{chave}", **valores) }
          .merge('super_admin_url' => "#{frontend_url}/super_admin/accounts/#{conta.id}")
  end

  # No fuso da conta, como o resto dos avisos dela; com o nome do fuso, porque quem lê é a equipe.
  def quando(conta, iso)
    hora = Time.zone.parse(iso.to_s)
    return iso.to_s if hora.nil?

    fuso = Crm::Timezone::Resolver.new(account: conta).name_or_default
    "#{hora.in_time_zone(fuso).strftime('%d/%m/%Y %H:%M')} (#{fuso})"
  end

  def frontend_url
    ENV.fetch('FRONTEND_URL', nil)
  end
end
