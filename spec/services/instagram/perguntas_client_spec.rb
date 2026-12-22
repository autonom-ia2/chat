require 'rails_helper'

# As perguntas prontas do Direct na Meta (#4012): mesmo caminho nos dois logins; na Página, sempre com platform=instagram.
RSpec.describe Instagram::PerguntasClient do
  let(:channel) { create(:channel_instagram) }
  let(:pagina) { create(:channel_instagram, login: 'facebook', page_id: '104000000000001') }
  let(:url) { 'https://graph.instagram.com/v22.0/me/messenger_profile' }
  let(:url_da_pagina) { 'https://graph.facebook.com/v22.0/me/messenger_profile' }
  let(:grupos) { Instagram::Portas::Grupos.de(['Vocês entregam aqui?']) }
  let(:json) { { 'Content-Type' => 'application/json' } }

  it 'lê, publica e apaga pelo login do Instagram', :aggregate_failures do
    token = { 'access_token' => channel.access_token }
    leitura = stub_request(:get, url).with(query: token.merge('fields' => 'ice_breakers'))
                                     .to_return(status: 200, headers: json, body: { data: grupos }.to_json)
    publicacao = stub_request(:post, url).with(query: token, headers: json, body: { platform: 'instagram', ice_breakers: grupos }.to_json)
                                         .to_return(status: 200, headers: json, body: { success: true }.to_json)
    remocao = stub_request(:delete, url).with(query: token, headers: json, body: { fields: ['ice_breakers'] }.to_json)
                                        .to_return(status: 200, headers: json, body: { success: true }.to_json)

    client = described_class.new(channel)
    expect(client.ler.data).to eq('data' => grupos)
    expect(client.publicar(grupos).ok).to be(true)
    expect(client.apagar.ok).to be(true)
    expect([leitura, publicacao, remocao]).to all(have_been_requested.once)
  end

  # Sem isso a Meta mexeria nas perguntas do Messenger da Página.
  it 'no login do Facebook, diz sempre que é o Instagram' do
    pedidos = [:get, :post, :delete].map do |verbo|
      stub_request(verbo, url_da_pagina).with(query: hash_including('platform' => 'instagram', 'access_token' => pagina.access_token))
                                        .to_return(status: 200, headers: json, body: { success: true }.to_json)
    end

    client = described_class.new(pagina)
    client.ler
    client.publicar(grupos)
    client.apagar

    expect(pedidos).to all(have_been_requested.once)
  end

  it 'a Meta que não responde ou recusa vira resultado, sem o token no log', :aggregate_failures do
    allow(Rails.logger).to receive(:warn)
    stub_request(:get, url).with(query: hash_including({})).to_timeout
    stub_request(:post, url).with(query: hash_including({}))
                            .to_return(status: 400, headers: json, body: { error: { code: 100, message: channel.access_token } }.to_json)

    client = described_class.new(channel)
    expect(client.ler).to have_attributes(ok: false, transient?: true)
    expect(client.publicar(grupos)).to have_attributes(ok: false, error_code: 100, transient?: false)
    expect(Rails.logger).to have_received(:warn).with(satisfy { |linha| linha.exclude?(channel.access_token) }).twice
  end
end
