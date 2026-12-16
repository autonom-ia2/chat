require 'rails_helper'

# #3931 — com funções personalizadas, o aviso do chat no ar vai também para quem mexe nos canais.
RSpec.describe Widget::AvisoDeChatNoAr do
  let(:account) { create(:account) }
  let!(:admin) { create(:user, :administrator, account: account) }
  let(:web_widget) { create(:channel_widget, account: account, website_url: 'https://loja.com.br') }

  before { account.enable_features!('conectar_site_novo') }

  def pessoa_com(*chaves, role: :agent)
    create(:user, account: account, role: role).tap do |pessoa|
      pessoa.account_users.find_by!(account: account).update!(custom_role: create(:custom_role, account: account, permissions: chaves))
    end
  end

  it 'avisa quem tem inbox_manage, uma vez cada, e não quem só vê os canais' do
    mexe = pessoa_com('inbox_manage')
    pessoa_com('inbox_view')
    pessoa_com('integration_manage')
    admin_com_funcao = pessoa_com('inbox_manage', role: :administrator)

    described_class.new(web_widget, 'https://loja.com.br').perform

    avisos = Notification.where(account: account, notification_type: 'site_no_ar')
    expect(avisos.map(&:user)).to contain_exactly(admin, mexe, admin_com_funcao)
  end
end
