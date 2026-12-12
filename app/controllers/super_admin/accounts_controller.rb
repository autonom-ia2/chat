class SuperAdmin::AccountsController < SuperAdmin::ApplicationController
  before_action :validate_suspension_metadata, only: :update

  # Overwrite any of the RESTful controller actions to implement custom behavior
  # For example, you may want to send an email after a foo is updated.
  #
  # def update
  #   super
  #   send_foo_updated_email(requested_resource)
  # end

  # Override this method to specify custom lookup behavior.
  # This will be used to set the resource for the `show`, `edit`, and `update`
  # actions.
  #
  # def find_resource(param)
  #   Foo.find_by!(slug: param)
  # end

  # The result of this lookup will be available as `requested_resource`

  # Override this if you have certain roles that require a subset
  # this will be used to set the records shown on the `index` action.
  #
  # def scoped_resource
  #   if current_user.super_admin?
  #     resource_class
  #   else
  #     resource_class.with_less_stuff
  #   end
  # end

  # Override `resource_params` if you want to transform the submitted
  # data before it's persisted. For example, the following would turn all
  # empty values into nil values. It uses other APIs such as `resource_class`
  # and `dashboard`:
  #
  def resource_params
    permitted_params = super
    permitted_params.extract!(:suspension_category, :suspension_reason)
    permitted_params[:limits] = permitted_params[:limits].to_h.compact if permitted_params.key?(:limits)
    permitted_params[:captain_models] = permitted_params[:captain_models].to_h.compact_blank.presence if permitted_params.key?(:captain_models)
    permitted_params[:selected_feature_flags] = selected_feature_flags if params[:enabled_features].present?
    permitted_params
  end

  def update
    requested_resource.with_lock do
      apply_suspension_metadata
      if params.dig(:enabled_features, :feature_instagram_assisted_onboarding).present? ||
         params.dig(:account, :feature_instagram_assisted_onboarding).present?
        requested_resource.internal_attributes[Instagram::Automation::AccountRollout::MARKER] = true
      end
      super
    end
  end

  # See https://administrate-prototype.herokuapp.com/customizing_controller_actions
  # for more information

  def seed
    Internal::SeedAccountJob.perform_later(requested_resource)
    # rubocop:disable Rails/I18nLocaleTexts
    redirect_back(fallback_location: [namespace, requested_resource], notice: 'Account seeding triggered')
    # rubocop:enable Rails/I18nLocaleTexts
  end

  def reset_cache
    requested_resource.reset_cache_keys
    # rubocop:disable Rails/I18nLocaleTexts
    redirect_back(fallback_location: [namespace, requested_resource], notice: 'Cache keys cleared')
    # rubocop:enable Rails/I18nLocaleTexts
  end

  def toggle_prospecting
    enabled = ActiveModel::Type::Boolean.new.cast(params[:enabled])

    if enabled
      Autonomia::Prospecting::Config.enable_for!(requested_resource)
    else
      Autonomia::Prospecting::Config.disable_for!(requested_resource)
    end

    redirect_back(
      fallback_location: [namespace, requested_resource],
      notice: "Autonomia Prospecting #{enabled ? 'enabled' : 'disabled'}"
    )
  end

  # A PESQUISA DE EMPRESA E DECISOR (chat#683): enriquecimento por site hoje, pesquisa da E3 depois. Só o
  # superadmin liga, porque roda em chave nossa de plataforma.
  def toggle_prospecting_research
    enabled = ActiveModel::Type::Boolean.new.cast(params[:enabled])

    if enabled
      Autonomia::Prospecting::Config.enable_research_for!(requested_resource)
    else
      Autonomia::Prospecting::Config.disable_research_for!(requested_resource)
    end

    redirect_back(
      fallback_location: [namespace, requested_resource],
      notice: "Prospecting research #{enabled ? 'enabled' : 'disabled'}"
    )
  end

  # Motor da nota da prospecção da conta (#681): 'legacy' ou 'orth'. Só o superadmin vira, conta a conta, depois de o
  # Rodrigo aprovar a comparação (rake prospecting:score_shadow_report). Virar não reescreve lead nem busca antiga.
  def toggle_prospecting_score_engine
    setting = Autonomia::Prospecting::Setting.for_account(requested_resource)
    setting.score_engine = params[:engine]

    if setting.save
      redirect_back(fallback_location: [namespace, requested_resource], notice: "Prospecting score engine: #{setting.score_engine}")
    else
      redirect_back(fallback_location: [namespace, requested_resource], flash: { error: setting.errors[:metadata].to_sentence })
    end
  end

  # #3719 PR 3a ("Dois botões"): a marca da Cotação é a liberação sem cobrança, espelhada no plano
  # (`Insurance::Liberacao`). Tirar a Cotação da conta na hora é o bloqueio, abaixo.
  def toggle_insurance
    enabled = ActiveModel::Type::Boolean.new.cast(params[:enabled])
    Autonomia::Insurance::Liberacao.mudar!(requested_resource, enabled)
    redirect_back(fallback_location: [namespace, requested_resource], notice: "Autonomia Insurance #{enabled ? 'enabled' : 'disabled'}")
  end

  # O FREIO DA COTAÇÃO NA CONTA (#3719 PR 3a): para de atender agora e nada é cobrado enquanto estiver bloqueada.
  # Desbloquear devolve a conta como estava (liberada, nos dias grátis, pagando ou em pausa).
  def bloquear_insurance
    Autonomia::Insurance::Config.bloquear!(requested_resource)
    redirect_back(fallback_location: [namespace, requested_resource], notice: t('super_admin.cotacao_bloqueio.bloqueada'))
  end

  def desbloquear_insurance
    Autonomia::Insurance::Config.desbloquear!(requested_resource)
    redirect_back(fallback_location: [namespace, requested_resource], notice: t('super_admin.cotacao_bloqueio.desbloqueada'))
  end

  # O RAMO ALÉM DE AUTO, LIGADO CONTA A CONTA (chat#323). Só os ramos dos especialistas mantidos: outro valor não
  # entra na lista, para a conta não guardar um ramo que nenhum especialista lê.
  def toggle_insurance_ramo
    ramo = params[:ramo].to_s
    unless Autonomia::Insurance::QuoteAgent::Builder.ramos_liberaveis.include?(ramo)
      # O valor recebido não volta na mensagem: o painel mostra o flash sem escapar (revisão da #604).
      # rubocop:disable Rails/I18nLocaleTexts
      return redirect_back(fallback_location: [namespace, requested_resource], alert: 'Ramo desconhecido')
      # rubocop:enable Rails/I18nLocaleTexts
    end

    enabled = ActiveModel::Type::Boolean.new.cast(params[:enabled])
    if enabled
      Autonomia::Insurance::Config.liberar_ramo!(requested_resource, ramo)
    else
      Autonomia::Insurance::Config.bloquear_ramo!(requested_resource, ramo)
    end

    redirect_back(fallback_location: [namespace, requested_resource],
                  notice: "Autonomia Insurance #{ramo} #{enabled ? 'enabled' : 'disabled'}")
  end

  # As chaves da carteira de seguros por conta, que nascem desligadas: a leitura de apólice por PDF (E6, #2899, chamada
  # paga) e a cotação da renovação (E8, #2901). `chave`: `leitura` ou `cotacao`.
  CHAVES_DA_CARTEIRA = { 'leitura' => [Carteira::Leitor::Liberado, 'Insurance policy PDF reading'],
                         'cotacao' => [Carteira::Cotacao::Liberada, 'Insurance renewal quote'] }.freeze

  def toggle_carteira
    chave, nome = CHAVES_DA_CARTEIRA[params[:chave].to_s]
    # O valor recebido não volta na mensagem: o painel mostra o flash sem escapar (revisão da #604).
    # rubocop:disable Rails/I18nLocaleTexts
    return redirect_back(fallback_location: [namespace, requested_resource], alert: 'Unknown insurance key') if chave.nil?
    # rubocop:enable Rails/I18nLocaleTexts

    enabled = ActiveModel::Type::Boolean.new.cast(params[:enabled])
    enabled ? chave.ligar!(requested_resource) : chave.desligar!(requested_resource)
    redirect_back(fallback_location: [namespace, requested_resource], notice: "#{nome} #{enabled ? 'enabled' : 'disabled'}")
  end

  # #3331: a permissão de receber grupos do WhatsApp nas caixas WAHA da conta. Não muda as caixas que já existem.
  def toggle_whatsapp_groups
    enabled = ActiveModel::Type::Boolean.new.cast(params[:enabled])
    enabled ? Waha::GruposDaConta.ligar!(requested_resource) : Waha::GruposDaConta.desligar!(requested_resource)
    redirect_back(fallback_location: [namespace, requested_resource],
                  notice: t("waha_grupos_da_conta.#{enabled ? 'ligou' : 'desligou'}"))
  end

  def destroy
    account = Account.find(params[:id])

    DeleteObjectJob.perform_later(account) if account.present?
    # rubocop:disable Rails/I18nLocaleTexts
    redirect_back(fallback_location: [namespace, requested_resource], notice: 'Account deletion is in progress.')
    # rubocop:enable Rails/I18nLocaleTexts
  end

  private

  # Fork: the form posts every feature with 'true' or 'false'; only the 'true' ones count.
  def selected_feature_flags
    flags = params[:enabled_features].select { |_key, value| value == 'true' }.keys.map(&:to_sym)
    SuperAdmin::AccountFeaturesHelper.with_hidden_features(flags, (requested_resource if params[:id]))
  end

  def validate_suspension_metadata
    return unless suspension_metadata_required?

    validate_suspension_category
    validate_suspension_reason
    return if requested_resource.errors.empty?

    requested_resource.assign_attributes(resource_params.except(:manually_managed_features))
    render :edit,
           locals: { page: Administrate::Page::Form.new(dashboard, requested_resource) },
           status: :unprocessable_entity
  end

  def validate_suspension_category
    if suspension_details[:category].blank?
      requested_resource.errors.add(:suspension_category, :blank)
    elsif Account::SUSPENSION_CATEGORIES.exclude?(suspension_details[:category])
      requested_resource.errors.add(:suspension_category, :inclusion)
    end
  end

  def validate_suspension_reason
    if suspension_details[:reason].blank?
      requested_resource.errors.add(:suspension_reason, :blank)
    elsif suspension_details[:reason].length > 256
      requested_resource.errors.add(:suspension_reason, :too_long, count: 256)
    end
  end

  def suspension_metadata_required?
    return false unless target_status == 'suspended'

    requested_resource.active? ||
      requested_resource.suspension_history.present? ||
      suspension_details.values.any?(&:present?)
  end

  def apply_suspension_metadata
    return unless target_status == 'suspended'

    history = suspension_history_with_changes
    return if history.blank?

    requested_resource.internal_attributes = requested_resource.internal_attributes.merge('suspensions' => history)
  end

  def suspension_history_with_changes
    history = requested_resource.suspension_history.map(&:dup)
    return history << new_suspension_event.merge('suspended_by' => current_super_admin.id) if requested_resource.active?
    return append_legacy_suspension(history) if history.empty?
    return unless suspension_metadata_changed?(history.last)

    history.tap { |events| events[-1] = events.last.merge(suspension_details.stringify_keys) }
  end

  def append_legacy_suspension(history)
    return if suspension_details.values.none?(&:present?)

    history << new_suspension_event
  end

  def new_suspension_event
    suspension_details.stringify_keys.merge('suspended_at' => Time.current.iso8601)
  end

  def suspension_metadata_changed?(latest_suspension)
    latest_suspension.values_at('category', 'reason') != suspension_details.values_at(:category, :reason)
  end

  def suspension_details
    @suspension_details ||= {
      category: params.dig(:account, :suspension_category).to_s,
      reason: params.dig(:account, :suspension_reason).to_s.strip
    }
  end

  def target_status
    params.dig(:account, :status).to_s
  end
end

SuperAdmin::AccountsController.prepend_mod_with('SuperAdmin::AccountsController')
