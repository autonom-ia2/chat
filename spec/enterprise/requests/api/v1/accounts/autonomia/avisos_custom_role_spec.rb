require 'rails_helper'

# #4085 — quem recebe aviso do Guia por função também conta e marca os dele; o que deixou de poder ver some.
RSpec.describe 'Guia da Plataforma — avisos por função', type: :request do
  let(:account) { create(:account) }
  let(:pessoa) { create(:user, account: account, role: :agent) }
  let(:rota) { "/api/v1/accounts/#{account.id}/autonomia/avisos" }

  before { allow(Autonomia::Guide::Seed).to receive(:eligible?).and_return(true) }

  def com_funcao(*chaves)
    account.account_users.find_by!(user: pessoa).update!(custom_role: create(:custom_role, account: account, permissions: chaves))
  end

  def aviso!(chave)
    Autonomia::Guide::Aviso.create!(account: account, user: pessoa, chave: chave, gravidade: 'agir', texto: 'Olhe isto.')
  end

  def listar
    get rota, params: { estado: 'novo' }, headers: pessoa.create_new_auth_token
    response.parsed_body
  end

  it 'quem vê os custos conta e marca o de gasto, e não alcança o de administrador', :aggregate_failures do
    gasto = aviso!('gasto:1:2:3:2026-12-24')
    queda = aviso!('whatsapp_api:1:2:3')
    com_funcao('financial_view')

    expect(listar).to include('novos' => 1, 'avisos' => [a_hash_including('id' => gasto.id)])

    patch "#{rota}/#{gasto.id}", params: { estado: 'visto' }, headers: pessoa.create_new_auth_token, as: :json
    expect(gasto.reload.estado).to eq('visto')
    patch "#{rota}/#{queda.id}", params: { estado: 'visto' }, headers: pessoa.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'quem deixou de ver os custos não lê mais o de gasto', :aggregate_failures do
    aviso!('gasto:1:2:3:2026-12-24')

    com_funcao('integration_manage')
    expect(listar).to include('novos' => 0, 'avisos' => [])

    com_funcao('contact_view')
    listar
    expect(response).to have_http_status(:unauthorized)
  end
end
