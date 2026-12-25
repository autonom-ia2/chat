# "Escolher quem recebe" (#4229): a pessoa diz quem recebe a conversa, e aqui se completa o que falta para ela chegar lá: o
# funil, a caixa dentro dele, a passagem ligada e a pessoa na caixa.
#
# O resto do ajuste do CRM fica como está: quando chamar, como entregar, a etapa com regra própria ligada e os outros funis.
# Tudo ou nada, numa transação: no fim, confere se a conversa chega mesmo a quem foi escolhido. Não chega, nada muda.
#
#   EscolherQuemRecebe.new(agente:, inboxes:, user:, pessoa: nil).perform   # pessoa nil: alguém da equipe. -> true | false
#   EscolherQuemRecebe.new(..., agente_de_ia: leo)   # quem já recebe num canal é o Léo: completa os outros com ele
class Crm::Entrega::EscolherQuemRecebe
  # O funil em que as conversas desta caixa vão cair quando nenhum as recebe hoje: um a que ela já está ligada, o principal
  # da conta, o primeiro. Só um que não mande nada sozinho ao cliente: quem escolheu quem recebe não pediu lembrete nem
  # retorno. nil: nenhum serve, e nasce um.
  def self.funil_para(inbox)
    ativos = inbox.account.crm_pipelines.active.order(:position, :id).select { |funil| funil.stages.exists? && nao_escreve_ao_cliente?(funil) }
    ligados = inbox.crm_pipeline_inboxes.pluck(:pipeline_id)
    ativos.find { |funil| ligados.include?(funil.id) } || ativos.find(&:is_default?) || ativos.first
  end

  def self.nao_escreve_ao_cliente?(funil)
    config = Crm::Ai::Config
    return false if config.auto_followup_settings(funil)[:enabled]
    return false if config.service_reminders_settings(funil).slice(*config::SERVICE_REMINDER_KINDS).values.any?
    return false if config.pipeline_callback_enabled?(funil) && config.pipeline_callback_mode(funil) != 'reminder'

    !automacao_ligada?(funil)
  end

  def self.automacao_ligada?(funil) = Crm::StageAutomation.enabled.exists?(pipeline_id: funil.id)

  def initialize(agente:, inboxes:, user:, pessoa: nil, agente_de_ia: nil)
    @agente = agente
    @account = agente.account
    @inboxes = inboxes
    @user = user
    @pessoa = pessoa
    @agente_de_ia = agente_de_ia
  end

  def perform
    chega = false
    ActiveRecord::Base.transaction do
      # Dois toques, ou duas abas, não criam dois funis.
      @account.lock!
      @inboxes.each { |inbox| completar(inbox) }
      chega = @inboxes.all? { |inbox| chega?(inbox.reload) }
      raise ActiveRecord::Rollback unless chega
    end
    chega
  end

  private

  def completar(inbox)
    por_na_caixa(inbox)
    ligar_ao_funil(inbox) if passagem(inbox).entradas.empty?
    passagem(inbox).entradas.each { |entrada| ligar_passagem(entrada) }
  end

  def chega?(inbox)
    final = passagem(inbox)
    final.acontece? && (@pessoa.nil? || final.entradas.all? { |entrada| final.quem_cuida(entrada.pipeline.id).include?(@pessoa) })
  end

  def passagem(inbox) = Crm::Entrega::PassagemDaCaixa.new(inbox, agente: @agente)

  def por_na_caixa(inbox)
    inbox.add_members([@pessoa.id]) if @pessoa && inbox.inbox_members.where(user_id: @pessoa.id).none?
  end

  def ligar_ao_funil(inbox)
    funil = self.class.funil_para(inbox) || criar_funil
    ajuste = @account.crm_inbox_settings.find_or_initialize_by(inbox: inbox)
    ajuste.subject_ai_mode = Crm::Caixas::IaDeAssunto.padrao(@account) if ajuste.new_record?
    ajuste.update!(crm_enabled: true, auto_create_card: true, default_pipeline: funil, default_stage: etapa_de_entrada(inbox, funil, ajuste))
    Crm::InboxSettings::PipelineLinkSyncer.new(inbox_setting: ajuste, user: @user).perform
  end

  def etapa_de_entrada(inbox, funil, ajuste)
    return ajuste.default_stage if ajuste.default_stage&.pipeline_id == funil.id

    funil.pipeline_inboxes.find_by(inbox_id: inbox.id)&.default_stage || funil.stages.order(:position, :id).first
  end

  # Só passa a conversa: sem o modelo de atendimento, que liga os lembretes ao cliente (Crm::Ai::Config), e sem o retorno
  # combinado. Quem quiser liga depois, no funil.
  def criar_funil
    funil = @account.crm_pipelines.create!(name: I18n.t('crm.quem_recebe.funil.nome'), is_default: sem_principal?, counts_as_sale: false,
                                           created_by: @user, metadata: { 'ai' => { 'callback_enabled' => false } })
    criar_etapas(funil)
    funil
  end

  def criar_etapas(funil)
    nomes = I18n.t('crm.quem_recebe.funil.etapas')
    nomes.each_with_index do |nome, ordem|
      funil.stages.create!(account: @account, name: nome, position: ordem, win_probability: 100 * ordem / (nomes.size - 1))
    end
  end

  def sem_principal? = @account.crm_pipelines.active.where(is_default: true).none?

  def ligar_passagem(entrada)
    # A mesma linha pode ter mudado agora há pouco, por outra caixa do agente.
    funil = entrada.pipeline.reload
    criar_etapas(funil) if funil.stages.none? # sem etapa, a conversa não entra no funil
    quando = Crm::Ai::Config.handoff_settings(nil, funil)[:trigger].presence || I18n.t('crm.quem_recebe.quando')
    ajustes = { enabled: true, handoff: { enabled: true, trigger: quando, **destino }, **sem_escrever_ao_cliente(funil) }
    Crm::Ai::SettingsUpdater.new(pipeline: funil, params: ajustes, stage_handoff: nas_etapas(funil, entrada.etapa)).perform
  end

  # O funil estava com a IA desligada, e ela volta para passar a conversa. O que voltaria junto a escrever ao cliente fica de
  # fora: o retorno combinado vira só lembrete para a equipe e, se há automação de etapa, a IA não move o card sozinha nem
  # cria um já numa etapa adiante.
  def sem_escrever_ao_cliente(funil)
    return {} if Crm::Ai::Config.pipeline_ai_enabled?(funil)

    { callback_mode: 'reminder', **(self.class.automacao_ligada?(funil) ? { auto_move_enabled: false, assunto_na_etapa: false } : {}) }
  end

  def destino
    return { pool_type: 'ai_agent', pool_id: @agente_de_ia.id } if @agente_de_ia

    @pessoa ? { pool_type: 'user', pool_id: @pessoa.id } : { pool_type: 'inbox', pool_id: nil }
  end

  # A etapa pode ter uma regra só dela, que vale no lugar da do funil. A de entrada, ligada, ganha o mesmo destino. A desligada
  # volta a seguir a do funil, para a conversa não ficar sem ninguém quando o card avança (#4236): a primeira tela da IA gravava
  # todas assim a cada Salvar, sem ninguém pedir. Se a passagem já valia, a desligada é uma exceção da conta, e fica.
  def nas_etapas(funil, entrada)
    com_regra = funil.stages.select { |etapa| etapa.metadata.to_h['ai_handoff'].present? }
    ligadas, desligadas = com_regra.partition { |etapa| Crm::Ai::Config::BOOLEAN.cast(etapa.metadata['ai_handoff']['enabled']) }
    desligadas = [] if ja_valia?(funil, entrada)

    ligadas.select { |etapa| etapa == entrada }.to_h { |etapa| [etapa.id.to_s, destino] }
           .merge(desligadas.to_h { |etapa| [etapa.id.to_s, { custom: false }] })
  end

  def ja_valia?(funil, entrada)
    Crm::Ai::Config.pipeline_ai_enabled?(funil) && [nil, entrada].all? { |etapa| Crm::Ai::Config.handoff_settings(etapa, funil)[:enabled] }
  end
end
