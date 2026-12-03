require 'rails_helper'

# #3326: ver as caixas (`inbox_view`) não é ser membro de uma. Só o vínculo com a caixa deixa reconectar.
RSpec.describe 'Reconexão do WhatsApp com função personalizada', type: :request do
  include_context 'with motor do whatsapp'

  let(:account) { create(:account) }
  let(:caixa) { caixa_waha(account) }

  before do
    caixa
    conferir!
    motor.mudar!('5511900000001', 'STOPPED')
  end

  def pessoa_com(*permissoes)
    user = create(:user, account: account, role: :agent)
    user.account_users.find_by(account: account).update!(custom_role: create(:custom_role, account: account, permissions: permissoes))
    user
  end

  def pedir(pessoa, caminho)
    post "/api/v1/accounts/#{account.id}/#{caminho}/#{caixa.id}/reconnect", headers: pessoa.create_new_auth_token, as: :json
    response.status
  end

  it '`inbox_view` sem ser membro não reconecta; sendo membro, sim' do
    pessoa = pessoa_com('inbox_view', 'conversation_manage')
    expect([pedir(pessoa, 'waha_member_connections'), pedir(pessoa, 'waha_inboxes')]).to eq([401, 401])

    create(:inbox_member, user: pessoa, inbox: caixa)
    expect([pedir(pessoa, 'waha_member_connections'), pedir(pessoa, 'waha_inboxes')]).to eq([200, 401])
  end

  it '`inbox_manage` usa o caminho de quem gerencia' do
    pessoa = pessoa_com('inbox_manage')

    expect([pedir(pessoa, 'waha_inboxes'), pedir(pessoa, 'waha_member_connections')]).to eq([200, 401])
  end
end
