require 'rails_helper'

RSpec.describe DashboardController, type: :request do
  def body_of(path)
    with_modified_env AUTONOMIA_SSO_AUTO_REDIRECT: 'false' do
      get path
    end
    expect(response).to have_http_status(:success)
    response.body
  end

  it 'keeps the installation scripts out of the invitation page' do
    create(:installation_config, name: 'DASHBOARD_SCRIPTS', value: '<script id="installation-script"></script>')
    GlobalConfig.clear_cache('DASHBOARD_SCRIPTS')

    expect(body_of('/accept-invitation')).not_to include('installation-script')
    expect(body_of('/app/login')).to include('installation-script')
  ensure
    GlobalConfig.clear_cache('DASHBOARD_SCRIPTS')
  end
end
