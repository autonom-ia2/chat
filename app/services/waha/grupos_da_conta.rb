# A permissão "Receber mensagens de grupos do WhatsApp", por conta (#3331). Desligada (padrão): a caixa WAHA segue o padrão
# da instalação, que é ignorar grupos (Waha::Config.session_ignore). Ligada: toda caixa que o painel configura no motor
# nasce recebendo grupos.
#
# Quem usa: Waha::InboxProvisioner (caixa nova, refeita, reaproveitada ou criada por convite) e a tarefa das caixas que já
# existem (Waha::ExistingInboxMigrationPlanner). Ligar ou desligar aqui não fala com o motor: caixa existente só muda pela
# tarefa.
#
# Marca no jsonb interno `accounts.internal_attributes` (não editável pelo usuário), como Autonomia::Agents::Fase2, sem bit
# de feature_flags: flag nova nasce ligada em todas as contas, e esta é exceção autorizada conta a conta.
module Waha::GruposDaConta
  BOOLEAN = ActiveModel::Type::Boolean.new
  INTERNAL_ATTR_KEY = 'waha_receber_grupos'.freeze

  module_function

  def ligada?(account)
    return false if account.blank?

    BOOLEAN.cast(account.internal_attributes.to_h[INTERNAL_ATTR_KEY]) || false
  end

  def ligar!(account)
    gravar!(account, true)
  end

  def desligar!(account)
    gravar!(account, false)
  end

  # Os filtros com que a sessão nasce: os da instalação, com grupos liberados na conta autorizada.
  def ignore_da_sessao(account, padrao)
    ligada?(account) ? padrao.merge(groups: false) : padrao
  end

  # Com a linha travada e relida: as outras marcas de `internal_attributes` gravadas por outro pedido ficam.
  def gravar!(account, ligada)
    account.with_lock do
      account.update!(internal_attributes: account.internal_attributes.to_h.merge(INTERNAL_ATTR_KEY => ligada))
    end
    account
  end
  private_class_method :gravar!
end
