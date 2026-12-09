# A chave com que o conector da caixa fala com o painel (#3595). Ela é a de uma pessoa: a dona da conexão, gravada na caixa
# (`account_token_owner_user_id`). Em 09/12/2026 a dona foi rebaixada a agente, o painel passou a recusar o que o conector
# gravava (401), as mensagens de 10 caixas pararam de entrar, e o conector entrou em laço até travar o painel de todas as contas.
#
# Por isso a conexão segue a pessoa, sem ninguém precisar fazer nada e sem aviso na tela (é coisa interna):
# - a dona deixou de ser administradora ou saiu da conta: as conexões passam para quem fez a mudança, se for administrador da
#   conta, senão para o administrador mais antigo. É a mesma regra do Waha::Conexoes::SessaoPerdida;
# - a dona gerou uma chave nova: a conexão continua com ela, com a chave nova.
#
# Cada caixa muda no motor primeiro (o App, conferido lendo de volta) e só depois no painel. Se o motor falhar, o painel continua
# apontando a dona antiga, e a próxima tentativa encontra a caixa de novo.
class Waha::Conexoes::DonoDaChave
  DONO = Waha::RichNative::Inbound::OWNER_KEY
  NaoConfirmado = Class.new(StandardError)

  def initialize(account)
    @account = account
  end

  # A pessoa `de` não pode mais ser dona das conexões desta conta.
  def passar!(de:, quem_pediu: nil)
    caixas = caixas_de(de)
    return if caixas.empty?

    novo = sucessor(de, quem_pediu)
    return Rails.logger.error("[waha][dono] conta sem administrador para as conexões account=#{@account.id} de=#{de}") if novo.nil?

    apontar_todas!(caixas, novo)
  end

  # A pessoa `dono` trocou a chave: as conexões dela passam a usar a nova.
  def renovar!(dono)
    apontar_todas!(caixas_de(dono.id), dono)
  end

  private

  def caixas_de(user_id)
    Channel::Api.joins(:inbox).where(inboxes: { account_id: @account.id })
                .where("channel_api.additional_attributes ->> 'provider' = 'waha'")
                .where("channel_api.additional_attributes ->> '#{DONO}' = ?", user_id.to_s).to_a
  end

  def sucessor(de, quem_pediu)
    administradores = @account.account_users.human.administrator.where.not(user_id: de)
    administradores.find_by(user_id: quem_pediu)&.user || administradores.order(:id).first&.user
  end

  # Uma caixa que falhou não segura as outras. No fim, a falha sobe para o job tentar de novo: as que já passaram não aparecem mais
  # (o painel já aponta o novo dono) e as que falharam continuam apontando o antigo.
  def apontar_todas!(caixas, dono)
    chave = (dono.access_token || dono.create_access_token).token
    falhas = caixas.filter_map { |canal| apontar(canal, dono, chave) }
    raise falhas.first if falhas.any?
  end

  def apontar(canal, dono, chave)
    gravar_no_motor!(canal, chave)
    canal.update!(additional_attributes: canal.additional_attributes.merge(DONO => dono.id))
    nil
  rescue Waha::Client::Error, NaoConfirmado => e
    Rails.logger.error("[waha][dono] conexão não passou inbox=#{canal.inbox.id} #{e.class}")
    e
  end

  def gravar_no_motor!(canal, chave)
    client = ConversaCanal::ClienteDoMotor.para(canal)
    app_id = canal.additional_attributes['app_id'].presence || raise(Waha::Client::NotFound, 'caixa sem app_id')
    app = client.get_app(app_id)
    return if app.dig('config', 'accountToken') == chave

    client.update_app(app_id, app.merge('config' => app['config'].merge('accountToken' => chave)))
    raise NaoConfirmado, 'chave não confirmada no motor' unless client.get_app(app_id).dig('config', 'accountToken') == chave
  end
end
