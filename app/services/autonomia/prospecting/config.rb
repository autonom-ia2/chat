module Autonomia::Prospecting::Config
  BOOLEAN = ActiveModel::Type::Boolean.new
  INTERNAL_ATTR_KEY = 'autonomia_prospecting_enabled'.freeze
  # Pesquisa de empresa e decisor (enriquecimento por site hoje, pesquisa da E3 depois). Só o superadmin liga (#683).
  RESEARCH_ATTR_KEY = 'autonomia_prospecting_research_enabled'.freeze

  # A Prospecção abre na conta: a marca do super admin OU um plano da Prospecção (#3912), inclusive em pausa: no fim
  # dos dias grátis sem o OK, só as buscas novas param (decisão 3, PR 3); listas, empresas, funil e exportação
  # continuam. Boolean estrito (true/false): o payload da conta e os guardas da tela comparam com `=== true`.
  def self.enabled?(account)
    return false if account.blank?

    marca?(account) || plano(account).present?
  end

  # A MARCA DO SUPER ADMIN (#3912). Liga a Prospecção na conta e, desde o plano da Prospecção, é também a liberação sem
  # cobrança, como a marca da Cotação (`Insurance::Config.account_enabled?`): só a `Prospecting::Liberacao` escreve
  # (enable_for!/disable_for!), espelhando no plano.
  def self.marca?(account)
    flag?(account, INTERNAL_ATTR_KEY)
  end

  def self.plano(account)
    ::Autonomia::PlanoDeAgente.de(account, ::Autonomia::PlanoDeAgente::PROSPECCAO)
  end

  def self.enable_for!(account)
    update_internal_attribute!(account, INTERNAL_ATTR_KEY, true)
  end

  def self.disable_for!(account)
    update_internal_attribute!(account, INTERNAL_ATTR_KEY, false)
  end

  def self.research_enabled?(account)
    flag?(account, RESEARCH_ATTR_KEY)
  end

  def self.enable_research_for!(account)
    update_internal_attribute!(account, RESEARCH_ATTR_KEY, true)
  end

  def self.disable_research_for!(account)
    update_internal_attribute!(account, RESEARCH_ATTR_KEY, false)
  end

  def self.flag?(account, key)
    BOOLEAN.cast(account&.internal_attributes&.[](key)) || false
  end

  def self.update_internal_attribute!(account, key, enabled)
    account.internal_attributes = account.internal_attributes.to_h.merge(key => enabled)
    account.save!
    account
  end
end
