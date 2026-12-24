# Quem ligou o lembrete (#4143) não pode aceitar o custo da Meta: o pedido vai para o sino de quem pode, com o caminho para a
# tela. Recebe quem tem a chave do financeiro e pode mexer em "Ajustar renovações". Pedir de novo troca o aviso anterior pelo
# novo, e o pedido sai do sino quando não falta mais autorizar. Só no painel, e sem dado de cliente.
class Carteira::Renovacao::AvisoAoCliente::PedirAutorizacao
  Aviso = Carteira::Renovacao::AvisoAoCliente
  PEDIDO = 'autorizar_lembrete'.freeze

  def self.pedida?(config)
    config.persisted? && pedidos(config).exists?
  end

  # Tira do sino o pedido atendido, e também o de um lembrete que a conta desligou.
  def self.recolher(config)
    return if Aviso.ligado?(config) && Aviso::Modelos.falta_autorizar(Aviso.caixa(config))

    pedidos(config).destroy_all
  end

  def self.pedidos(config)
    config.notifications.where("notifications.meta->>'pedido' = ?", PEDIDO)
  end
  private_class_method :pedidos

  def initialize(config)
    @config = config
    @account = config.account
  end

  def call
    @account.account_users.includes(:user).select { |vinculo| recebe?(vinculo) }.each do |vinculo|
      Notification.create!(notification_type: Carteira::Aviso::TIPO, user: vinculo.user, account: @account, primary_actor: @config,
                           meta: { 'pedido' => PEDIDO })
    end
  end

  private

  def recebe?(vinculo)
    Aviso.pode_autorizar?(vinculo) && Carteira::Renovacao::Ajustes.pode_mudar?(vinculo)
  end
end
