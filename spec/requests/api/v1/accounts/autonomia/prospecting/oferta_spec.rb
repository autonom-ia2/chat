require 'rails_helper'

# #3912 PR 2 — a oferta da Prospecção (decisões 1 e 5). Ler o preço e começar é só do administrador da conta: nem a
# função com a Prospecção inteira começa (plano com a Hub2You não vira chave de função). Os dias grátis contam de agora.
RSpec.describe 'Autonomia Prospecting: oferta', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, :administrator, account: account) }
  let(:com_a_prospeccao) do
    pessoa = create(:user, account: account, role: :agent)
    pessoa.account_users.find_by(account: account)
          .update!(custom_role: create(:custom_role, account: account, permissions: %w[prospecting_view prospecting_manage]))
    pessoa
  end
  let(:chave) { Autonomia::PlanoDeAgente::PROSPECCAO }
  let(:config) { Autonomia::Prospecting::Config }
  let(:base) { "/api/v1/accounts/#{account.id}/autonomia/prospecting" }

  before do
    account.enable_features!('prospeccao_oferta')
    preco = Autonomia::PrecosDosAgentes.de(chave).with(oferta_ligada: true)
    allow(Autonomia::PrecosDosAgentes).to receive(:de).and_call_original
    allow(Autonomia::PrecosDosAgentes).to receive(:de).with(chave).and_return(preco)
  end

  def pedir(verbo, caminho, quem)
    send(verbo, "#{base}/#{caminho}", headers: quem.create_new_auth_token, as: :json)
    response.parsed_body
  end

  it 'o administrador lê o preço e começa: o plano nasce da oferta, os dias contam de agora e a Prospecção abre' do
    expect(config.oferta?(account)).to be(true)
    expect(pedir(:get, 'oferta', admin)['payload']).to eq('dias_gratis' => 7, 'preco_mensal_centavos' => 4_700, 'moeda' => 'BRL')

    freeze_time do
      expect(pedir(:post, 'oferta/comecar', admin)['payload']).to eq('pagina' => true)
      expect(config.plano(account)).to have_attributes(origem: 'oferta', liberado: false, gratis_desde: Time.current,
                                                       preco_mensal_centavos: 4_700, dias_gratis: 7)
    end
    expect(config.oferta?(account)).to be(false)
    expect(config.enabled?(account)).to be(true)
    expect(Autonomia::Agents::Contratados::Gratis.estado(account, chave).situacao).to eq('gratis')
  end

  it 'tocar de novo responde igual e não mexe no começo dos dias' do
    pedir(:post, 'oferta/comecar', admin)
    comeco = config.plano(account).gratis_desde

    travel 2.days do
      expect(pedir(:post, 'oferta/comecar', admin)['payload']).to eq('pagina' => true)
    end
    expect(config.plano(account).reload.gratis_desde).to eq(comeco)
    expect(Autonomia::PlanoDeAgente.where(account: account, agente: chave).count).to eq(1)
  end

  it 'a função com a Prospecção inteira não lê o preço nem começa (403)' do
    expect(pedir(:get, 'oferta', com_a_prospeccao)).to include('error' => 'somente_administrador')
    expect(response).to have_http_status(:forbidden)

    expect(pedir(:post, 'oferta/comecar', com_a_prospeccao)).to include('error' => 'somente_administrador')
    expect(response).to have_http_status(:forbidden)
    expect(config.plano(account)).to be_nil
  end

  it 'sem a oferta para a conta (flag desligada): 404 para todos, e nada é gravado' do
    account.disable_features!('prospeccao_oferta')
    [admin, com_a_prospeccao].each do |quem|
      pedir(:post, 'oferta/comecar', quem)
      expect(response).to have_http_status(:not_found)
    end
    expect(config.plano(account)).to be_nil
  end

  it 'a conta que já tem a Prospecção pela marca não vê a oferta (404)' do
    config.enable_for!(account)

    pedir(:get, 'oferta', admin)
    expect(response).to have_http_status(:not_found)
    expect(config.oferta?(account)).to be(false)
  end

  it 'com o interruptor da oferta desligado na instalação, não há oferta' do
    allow(Autonomia::PrecosDosAgentes).to receive(:de).with(chave).and_call_original

    expect(config.oferta?(account)).to be(false)
    pedir(:post, 'oferta/comecar', admin)
    expect(response).to have_http_status(:not_found)
  end

  it 'o payload da conta diz a oferta' do
    get "/api/v1/accounts/#{account.id}", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('autonomia_prospecting_oferta' => true, 'autonomia_prospecting_enabled' => false)
  end
end
