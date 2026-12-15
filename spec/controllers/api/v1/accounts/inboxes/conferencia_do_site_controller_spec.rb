require 'rails_helper'

# #3930 — a tela de conectar o site pede e consulta se o código do chat está na página.
RSpec.describe 'Api::V1::Accounts::Inboxes::ConferenciaDoSite', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:canal) { create(:channel_widget, account: account, website_url: 'https://loja.example.com') }
  let(:url) { url_da(canal.reload.inbox) }

  def url_da(caixa, conta = account)
    "/api/v1/accounts/#{conta.id}/inboxes/#{caixa.id}/conferencia_do_site"
  end

  def pedir(endereco = url, user: admin, params: {})
    post endereco, params: params, headers: user.create_new_auth_token, as: :json
  end

  def consultar(endereco = url, user: admin)
    get endereco, headers: user.create_new_auth_token, as: :json
  end

  it 'pede, espera e devolve só o resultado' do
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('loja.example.com').and_return(['93.184.216.34'])
    stub_request(:get, 'https://loja.example.com')
      .to_return(status: 200, body: "<html><body>#{canal.web_widget_script}</body></html>", headers: { 'Content-Type' => 'text/html' })

    consultar
    expect(response.parsed_body).to eq('estado' => 'sem_conferencia')

    expect { pedir }.to have_enqueued_job(Widget::ConferirSiteJob).with(canal.id, instance_of(String)).on_queue('low')
    expect(response).to have_http_status(:success)
    expect(response.parsed_body).to eq('estado' => 'conferindo')
    consultar
    expect(response.parsed_body).to eq('estado' => 'conferindo')

    perform_enqueued_jobs(only: Widget::ConferirSiteJob)
    consultar
    expect(response.parsed_body).to eq('estado' => 'codigo_na_pagina')
  end

  it 'não aceita endereço no pedido: vale o gravado no canal' do
    allow(Resolv).to receive(:getaddresses).and_return([])

    pedir(params: { url: 'http://169.254.169.254', website_url: 'http://169.254.169.254' })
    perform_enqueued_jobs(only: Widget::ConferirSiteJob)

    expect(Resolv).to have_received(:getaddresses).with('loja.example.com')
    expect(Resolv).not_to have_received(:getaddresses).with('169.254.169.254')
  end

  it '"conferindo" vence sozinho, e trocar o endereço esquece o pedido do antigo' do
    pedir
    validades = []
    Redis::Alfred.scan_each(match: "WIDGET::CONFERENCIA_DO_SITE::#{canal.id}::*") { |chave| validades << Redis::Alfred.ttl(chave) }
    expect(validades).to contain_exactly(be_between(1, 60))

    canal.update!(website_url: 'https://outra.example.com')
    consultar
    expect(response.parsed_body).to eq('estado' => 'sem_conferencia')
  end

  describe 'quem pode' do
    it 'recusa o agente, mesmo membro da caixa, e quem não entrou' do
      agente = create(:user, account: account, role: :agent)
      create(:inbox_member, user: agente, inbox: canal.reload.inbox)

      expect { pedir(user: agente) }.not_to have_enqueued_job(Widget::ConferirSiteJob)
      expect(response).to have_http_status(:unauthorized)
      consultar(user: agente)
      expect(response).to have_http_status(:unauthorized)
      post url, as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    it 'não alcança a caixa de outra conta' do
      de_fora = create(:channel_widget).reload.inbox

      expect { pedir(url_da(de_fora)) }.not_to have_enqueued_job(Widget::ConferirSiteJob)
      expect(response).to have_http_status(:not_found)
      pedir(url_da(de_fora, de_fora.account))
      expect(response).to have_http_status(:unauthorized)
    end

    it 'não vale para caixa que não é de site' do
      caixa = create(:channel_api, account: account).inbox

      expect { pedir(url_da(caixa)) }.not_to have_enqueued_job(Widget::ConferirSiteJob)
      expect(response).to have_http_status(:not_found)
      consultar(url_da(caixa))
      expect(response).to have_http_status(:not_found)
    end
  end

  it 'sem conseguir pôr o job na fila, não deixa a tela esperando' do
    allow(Widget::ConferirSiteJob).to receive(:perform_later).and_return(false)
    pedir
    consultar

    expect(response.parsed_body).to eq('estado' => 'sem_conferencia')
  end

  describe 'os limites' do
    it 'uma conferência por vez no mesmo endereço' do
      pedir
      expect { pedir }.not_to have_enqueued_job(Widget::ConferirSiteJob)
      expect(response.parsed_body).to eq('estado' => 'conferindo')
    end

    it 'por canal: trocar o endereço não abre mais pedidos' do
      stub_const('Widget::ConferenciaDoSite::POR_CANAL', 1)
      pedir
      canal.update!(website_url: 'https://outra.example.com')

      expect { pedir }.not_to have_enqueued_job(Widget::ConferirSiteJob)
      expect(response).to have_http_status(:too_many_requests)
      expect(response.parsed_body).to eq('estado' => 'limite')
      consultar
      expect(response.parsed_body).to eq('estado' => 'sem_conferencia')
    end

    it 'por conta: outro canal da mesma conta divide o limite' do
      stub_const('Widget::ConferenciaDoSite::POR_CONTA', 1)
      pedir

      expect { pedir(url_da(create(:channel_widget, account: account).reload.inbox)) }.not_to have_enqueued_job(Widget::ConferirSiteJob)
      expect(response).to have_http_status(:too_many_requests)
    end
  end
end
