require 'rails_helper'

RSpec.describe AccountDashboard do
  # As listas do dashboard são montadas ao carregar a classe. Para ver os dois ramos, o arquivo é avaliado de novo
  # dentro de um módulo anônimo, com ChatwootApp.enterprise? simulado, sem redefinir o AccountDashboard de verdade.
  def dashboard_com(enterprise:)
    allow(ChatwootApp).to receive_messages(enterprise?: enterprise, chatwoot_cloud?: false)
    Module.new.tap { |escopo| escopo.module_eval(Rails.root.join('app/dashboards/account_dashboard.rb').read) }::AccountDashboard
  end

  [true, false].each do |enterprise|
    it "mostra e edita o nicho dos agentes com enterprise?=#{enterprise}" do
      dashboard = dashboard_com(enterprise: enterprise)

      expect(dashboard::ATTRIBUTE_TYPES[:agents_niche]).to eq(AgentsNicheField)
      expect(dashboard::SHOW_PAGE_ATTRIBUTES).to include(:agents_niche)
      expect(dashboard::FORM_ATTRIBUTES).to include(:agents_niche)
      # #3860: a conexão assistida do Instagram saiu do Super Admin nas duas edições.
      expect(dashboard::ATTRIBUTE_TYPES).not_to have_key(:feature_instagram_assisted_onboarding)
      expect(dashboard::SHOW_PAGE_ATTRIBUTES).not_to include(:feature_instagram_assisted_onboarding)
      expect(dashboard::FORM_ATTRIBUTES).not_to include(:feature_instagram_assisted_onboarding)
    end

    it "mostra e edita a liberação dos agentes contratados com enterprise?=#{enterprise} (#3270)" do
      dashboard = dashboard_com(enterprise: enterprise)

      expect(dashboard::ATTRIBUTE_TYPES[:contratados_liberados]).to eq(ContratadosLiberadosField)
      expect(dashboard::SHOW_PAGE_ATTRIBUTES).to include(:contratados_liberados)
      expect(dashboard::FORM_ATTRIBUTES).to include(:contratados_liberados)
    end
  end
end
