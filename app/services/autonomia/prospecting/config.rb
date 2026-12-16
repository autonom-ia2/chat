module Autonomia::Prospecting::Config
  BOOLEAN = ActiveModel::Type::Boolean.new
  INTERNAL_ATTR_KEY = 'autonomia_prospecting_enabled'.freeze
  # Pesquisa de empresa e decisor (enriquecimento por site hoje, pesquisa da E3 depois). Só o superadmin liga (#683).
  RESEARCH_ATTR_KEY = 'autonomia_prospecting_research_enabled'.freeze

  OFERTA_FLAG = 'prospeccao_oferta'.freeze

  # #3912: duas respostas, como as da Cotação (`Insurance::Config`).
  # - `enabled?`: a Prospecção abre na conta. A marca do super admin OU um plano da Prospecção, inclusive em pausa: no
  #   fim dos dias grátis sem o OK, só as buscas novas param (decisão 3, PR 3); listas, empresas, funil e exportação
  #   continuam.
  # - `oferta?` (PR 2): a oferta aparece. A flag `prospeccao_oferta` da conta, o interruptor da oferta na página Preços
  #   dos agentes, e sem marca nem plano. Só quem administra a vê: quem confere é a tela e o `OfertaController`.
  # Boolean estrito (true/false): o payload da conta e os guardas da tela comparam com `=== true`.
  def self.enabled?(account)
    return false if account.blank?

    marca?(account) || plano(account).present?
  end

  def self.oferta?(account)
    return false if account.blank?

    account.feature_enabled?(OFERTA_FLAG) &&
      ::Autonomia::PrecosDosAgentes.de(::Autonomia::PlanoDeAgente::PROSPECCAO).oferta_ligada? &&
      !marca?(account) && plano(account).nil?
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

  # #3912 PR 3 (decisão 3): por que o plano está em pausa: 'gratis' (os dias grátis acabaram sem o OK) ou 'parou' (a
  # cobrança parada chegou ao fim); nil sem pausa. Só as buscas novas param: a da tela (`SearchesController#create`) e
  # a do passo da automação. A marca libera (`Gratis.estado` diz LIBERADO), e sem plano não há o que pausar.
  def self.pausa(account)
    plano = plano(account)
    return if plano.nil?

    estado = ::Autonomia::Agents::Contratados::Gratis.estado(account, ::Autonomia::PlanoDeAgente::PROSPECCAO, plano: plano)
    return unless estado.pausado?

    estado.parada ? 'parou' : 'gratis'
  end

  def self.buscas_pausadas?(account) = pausa(account).present?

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
