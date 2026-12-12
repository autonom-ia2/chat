# frozen_string_literal: true

# Gate em duas camadas do módulo Cotação (PRD Insurance §6), ISOLADO do sistema de features
# do Chatwoot (não toca featurable/feature_flags):
#   1) ENV master INSURANCE_QUOTING_ENABLED = kill-switch GLOBAL. OFF -> módulo indisponível
#      em TODAS as contas, mesmo as marcadas como habilitadas.
#   2) marca POR CONTA no jsonb interno `accounts.internal_attributes` (não editável pelo
#      usuário). Só libera nas contas marcadas explicitamente pelo SuperAdmin.
#
# Mesmo desenho de Autonomia::Agents::Config, SEM o auto-on global: Cotação nasce OFF e liga
# conta a conta (regra de rollout §59). Um único ponto de decisão para backend (controllers,
# jobs) e frontend (payload da conta + globalConfig).
module Autonomia::Insurance::Config
  BOOLEAN = ActiveModel::Type::Boolean.new
  ENV_KEY = 'INSURANCE_QUOTING_ENABLED'
  INTERNAL_ATTR_KEY = 'autonomia_insurance_enabled'
  BLOQUEADA_KEY = 'autonomia_insurance_bloqueada'
  # A lista dos bloqueios, `{ 'de' => hora, 'ate' => hora ou nil }`, do mais antigo para o mais novo.
  BLOQUEIOS_KEY = 'autonomia_insurance_bloqueios'
  OFERTA_FLAG = 'cotacao_oferta'
  AGENTE = ::Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO

  def self.master_enabled?
    BOOLEAN.cast(ENV.fetch(ENV_KEY, false)) || false
  end

  # #3719 PR 3a (decisão 15): três respostas separadas.
  # - `enabled?`: o agente cota (ferramentas, APIs, Central de Ajuda). ENV, não bloqueada, e a marca do super admin OU
  #   um plano do Agente de Cotação. A pausa do plano não entra aqui: quem a aplica é o `Operate.authorized_agent_inbox`.
  # - `pagina?`: a página da Cotação abre. A marca ou o plano, inclusive com o plano em pausa (o botão de voltar existe)
  #   e com a Cotação bloqueada (#3719 PR 3c: a página diz que está suspensa e com quem falar, em vez de sumir).
  # - `oferta?`: a oferta aparece. ENV, não bloqueada, a flag `cotacao_oferta` da conta, o interruptor da oferta na
  #   instalação (decisão 17), conta de seguros, e sem marca nem plano. Quem administra é a tela que confere (3b).
  # A marca é a liberação sem cobrança (decisão 4 e opção "Dois botões" do Rodrigo, 12/12); o freio é o bloqueio.
  #
  # Boolean estrito (true/false, nunca nil): o payload da conta (_account.json.jbuilder) e os
  # gates do FE comparam com `=== true`.
  def self.enabled?(account)
    return false if account.blank?

    master_enabled? && !bloqueada?(account) && (account_enabled?(account) || plano(account).present?)
  end

  def self.pagina?(account)
    return false if account.blank?

    master_enabled? && (account_enabled?(account) || plano(account).present?)
  end

  def self.oferta?(account)
    return false if account.blank? || !master_enabled? || bloqueada?(account)

    publico_da_oferta?(account) && !account_enabled?(account) && plano(account).nil?
  end

  # A flag da conta, o interruptor da oferta na página Preços dos agentes (decisão 17) e conta de seguros.
  def self.publico_da_oferta?(account)
    account.feature_enabled?(OFERTA_FLAG) && ::Autonomia::PrecosDosAgentes.de(AGENTE).oferta_ligada? &&
      ::Autonomia::Agents::Nicho.for(account).nicho == ::Autonomia::Agents::Nicho::SEGUROS
  end
  private_class_method :publico_da_oferta?

  def self.plano(account)
    ::Autonomia::PlanoDeAgente.de(account, AGENTE)
  end

  # O FREIO DA COTAÇÃO NA CONTA (#3719 PR 3a, opção "Dois botões" do Rodrigo, 12/12). Bloqueada, a Cotação para de
  # atender na hora (`Operate.authorized_agent_inbox`), a página e a oferta somem e nada é cobrado (Cobrança do mês).
  # Vale com marca ou plano; não mexe em nenhum dos dois, e desbloquear devolve a conta como estava. Só o super admin
  # escreve (spec de guarda). `bloqueada_em` é o começo do bloqueio: o que começou antes ainda é entregue (decisão 16).
  def self.bloqueada?(account)
    BOOLEAN.cast(account.internal_attributes.to_h[BLOQUEADA_KEY]) || false
  end

  # -> desde quando a Cotação está bloqueada, ou nil. Bloqueio sem data (gravado à mão) vale desde sempre.
  def self.bloqueada_em(account)
    periodos_bloqueados(account).last&.first if bloqueada?(account)
  end

  # -> [[começo, fim], ...] de todos os bloqueios (fim nil no que ainda dura). A Cobrança do mês lê daqui: o mês que
  # caiu num bloqueio continua sem cobrança depois do desbloqueio.
  def self.periodos_bloqueados(account)
    periodos = Array(account.internal_attributes.to_h[BLOQUEIOS_KEY]).filter_map do |periodo|
      comeco = Time.zone.parse(periodo.to_h['de'].to_s)
      [comeco, Time.zone.parse(periodo.to_h['ate'].to_s)] if comeco
    end
    return periodos unless bloqueada?(account) && (periodos.empty? || periodos.last.last)

    periodos + [[Time.zone.at(0), nil]]
  end

  # Com a conta travada: outra gravação dos atributos internos ao mesmo tempo não apaga esta. Bloquear o que já está
  # bloqueado, ou desbloquear o que não está, não muda nada (o começo e o fim de cada bloqueio não andam).
  def self.bloquear!(account, agora: Time.current)
    gravar_bloqueio!(account, bloquear: true) do |bloqueios|
      bloqueios + [{ 'de' => agora.iso8601, 'ate' => nil }]
    end
  end

  def self.desbloquear!(account, agora: Time.current)
    gravar_bloqueio!(account, bloquear: false) do |bloqueios|
      ultimo = bloqueios.last
      ultimo && ultimo['ate'].nil? ? bloqueios[0...-1] + [ultimo.merge('ate' => agora.iso8601)] : bloqueios
    end
  end

  def self.gravar_bloqueio!(account, bloquear:)
    account.with_lock do
      next if bloqueada?(account) == bloquear

      salvo = account.internal_attributes.to_h
      bloqueios = yield(Array(salvo[BLOQUEIOS_KEY]).map(&:to_h))
      account.internal_attributes = salvo.merge(BLOQUEADA_KEY => bloquear, BLOQUEIOS_KEY => bloqueios)
      account.save!
    end
    account
  end
  private_class_method :gravar_bloqueio!

  # A CONEXÃO COM O AGGER SEM A COTAÇÃO (E7, #2900; decisão do Rodrigo de 13/11). A conta pode conectar o Agger pela
  # Cotação ou pela carteira de seguros (trazer as apólices que a corretora já tem lá). É uma conexão só por conta, com
  # uma sessão só: as duas portas mostram o mesmo estado. Vale para a rota de conexão e para os jobs que a mantêm viva
  # (healthcheck e descoberta). As ferramentas da Lia continuam presas a `enabled?`: conta só com a carteira não cota.
  def self.conexao_permitida?(account)
    return false if account.blank?

    enabled?(account) || ::Carteira::Conector.disponivel?(account)
  end

  # Marca da conta, independente da ENV — é o que o SuperAdmin exibe e alterna. Desde o #3719 PR 3a é a liberação sem
  # cobrança da Cotação: só a `Insurance::Liberacao` escreve (enable_for!/disable_for!), espelhando no plano (spec de
  # guarda em spec/services/autonomia/insurance/cotacao_cobrada_spec.rb).
  def self.account_enabled?(account)
    BOOLEAN.cast(account.internal_attributes.to_h[INTERNAL_ATTR_KEY]) || false
  end

  def self.enable_for!(account)
    update_internal_attribute!(account, true)
    account
  end

  def self.disable_for!(account)
    update_internal_attribute!(account, false)
    account
  end

  # OS RAMOS ALÉM DE AUTO, LIGADOS CONTA A CONTA (chat#323, decisão do CEO em 22/09/2026). O especialista de um ramo
  # novo existe em todo agente de cotação, e só atende onde o SuperAdmin liberou o ramo nesta lista (e a conexão da
  # conta o tem habilitado, `QuoteAgent::Builder.atende?`). É o que permite ligar residencial primeiro na conta de
  # teste, conversar com a Lia de verdade, e só depois nas corretoras. Auto não passa por aqui.
  RAMOS_KEY = 'autonomia_insurance_ramos_liberados'

  def self.ramo_liberado?(account, ramo)
    return false if account.blank?

    Array(account.internal_attributes.to_h[RAMOS_KEY]).include?(ramo.to_s)
  end

  def self.liberar_ramo!(account, ramo)
    atualizar_ramos!(account, ramos_liberados(account) | [ramo.to_s])
  end

  def self.bloquear_ramo!(account, ramo)
    atualizar_ramos!(account, ramos_liberados(account) - [ramo.to_s])
  end

  def self.ramos_liberados(account)
    Array(account.internal_attributes.to_h[RAMOS_KEY]).map(&:to_s)
  end

  def self.atualizar_ramos!(account, ramos)
    account.internal_attributes = account.internal_attributes.to_h.merge(RAMOS_KEY => ramos)
    account.save!
    account
  end
  private_class_method :atualizar_ramos!

  def self.update_internal_attribute!(account, enabled)
    account.internal_attributes = account.internal_attributes.to_h.merge(INTERNAL_ATTR_KEY => enabled)
    account.save!
  end
  private_class_method :update_internal_attribute!
end
