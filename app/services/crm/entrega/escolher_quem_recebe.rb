# "Escolher quem recebe" (#4229): a pessoa diz quem recebe a conversa, e aqui se completa o que falta para ela chegar lá: o
# funil, a caixa dentro dele, a passagem ligada e a pessoa na caixa.
#
# O resto do ajuste do CRM fica como está: quando chamar, como entregar, as outras etapas e os outros funis.
# Tudo ou nada, numa transação.
#
#   EscolherQuemRecebe.new(account:, inboxes:, user:, pessoa: nil).perform   # pessoa nil: alguém da equipe
class Crm::Entrega::EscolherQuemRecebe
  # O funil em que as conversas desta caixa vão cair quando nenhum as recebe hoje: um a que ela já está ligada, o principal
  # da conta, o primeiro. nil numa conta sem funil.
  def self.funil_para(inbox)
    ativos = inbox.account.crm_pipelines.active.order(:position, :id)
    ativos.joins(:pipeline_inboxes).find_by(crm_pipeline_inboxes: { inbox_id: inbox.id }) || ativos.find_by(is_default: true) || ativos.first
  end

  def initialize(account:, inboxes:, user:, pessoa: nil)
    @account = account
    @inboxes = inboxes
    @user = user
    @pessoa = pessoa
  end

  def perform
    ActiveRecord::Base.transaction do
      # Dois toques, ou duas abas, não criam dois funis.
      @account.lock!
      @inboxes.each { |inbox| completar(inbox) }
    end
  end

  private

  def completar(inbox)
    por_na_caixa(inbox)
    passagem = Crm::Entrega::PassagemDaCaixa.new(inbox)
    if passagem.vinculos.empty?
      ligar_ao_funil(inbox)
      passagem = Crm::Entrega::PassagemDaCaixa.new(inbox)
    end
    passagem.vinculos.each { |vinculo| ligar_passagem(vinculo) }
  end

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
    textos = I18n.t('crm.quem_recebe.funil')
    funil = @account.crm_pipelines.create!(name: textos[:nome], is_default: true, counts_as_sale: false, created_by: @user,
                                           metadata: { 'ai' => { 'callback_enabled' => false } })
    ultima = textos[:etapas].size - 1
    textos[:etapas].each_with_index do |nome, ordem|
      funil.stages.create!(account: @account, name: nome, position: ordem, win_probability: 100 * ordem / ultima)
    end
    funil
  end

  def ligar_passagem(vinculo)
    # A mesma linha pode ter mudado agora há pouco, por outra caixa do agente.
    funil = vinculo.pipeline.reload
    entrada = Crm::Conversations::FunilDaCaixa.entrada(vinculo)
    quando = Crm::Ai::Config.handoff_settings(nil, funil)[:trigger].presence || I18n.t('crm.quem_recebe.quando')
    Crm::Ai::SettingsUpdater.new(
      pipeline: funil, params: { enabled: true, handoff: { enabled: true, trigger: quando, **destino } }, stage_handoff: na_etapa(entrada)
    ).perform
  end

  def destino
    @pessoa ? { pool_type: 'user', pool_id: @pessoa.id } : { pool_type: 'inbox', pool_id: nil }
  end

  # A etapa em que a conversa entra pode ter uma regra só dela, que vale no lugar da do funil: ligada, ganha o mesmo
  # destino; desligada, volta a seguir a do funil.
  def na_etapa(etapa)
    propria = etapa&.metadata.to_h['ai_handoff']
    return {} if propria.blank?

    { etapa.id.to_s => Crm::Ai::Config::BOOLEAN.cast(propria['enabled']) ? destino : { custom: false } }
  end
end
