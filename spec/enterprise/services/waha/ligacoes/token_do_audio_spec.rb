require 'rails_helper'

describe Waha::Ligacoes::TokenDoAudio do
  let(:segredo) { 'x' * 40 }

  it 'assina no formato que o motor confere (c2y-calls-1), com validade abaixo de 120 s' do
    agora = Time.zone.at(1_800_000_000)
    token = with_modified_env(C2Y_CALLS_WS_SECRET: segredo) { described_class.emitir(sessao: 's1', call_id: 'C1', agora: agora) }

    payload, assinatura = token.split('.')
    expect(JSON.parse(Base64.urlsafe_decode64(payload))).to eq('v' => 1, 's' => 's1', 'c' => 'C1', 'exp' => 1_800_000_100)
    expect(assinatura).to eq(Base64.urlsafe_encode64(OpenSSL::HMAC.digest('SHA256', segredo, payload), padding: false))
    expect(token).not_to include('=')
  end

  it 'assina o token de quem ouve (#3890): v2, lado listen e o id da pessoa' do
    agora = Time.zone.at(1_800_000_000)
    token = with_modified_env(C2Y_CALLS_WS_SECRET: segredo) do
      described_class.emitir_para(sessao: 's1', call_id: 'C1', ouvinte: 'u12', agora: agora)
    end

    payload, assinatura = token.split('.')
    dados = JSON.parse(Base64.urlsafe_decode64(payload))
    expect(dados.except('n')).to eq('v' => 2, 's' => 's1', 'c' => 'C1', 'exp' => 1_800_000_100, 'r' => 'listen', 'l' => 'u12')
    expect(dados['n'].size).to eq(8)
    outro = with_modified_env(C2Y_CALLS_WS_SECRET: segredo) do
      described_class.emitir_para(sessao: 's1', call_id: 'C1', ouvinte: 'u12', agora: agora)
    end
    expect(outro).not_to eq(token)
    expect(assinatura).to eq(Base64.urlsafe_encode64(OpenSSL::HMAC.digest('SHA256', segredo, payload), padding: false))

    principal = with_modified_env(C2Y_CALLS_WS_SECRET: segredo) do
      described_class.emitir_para(sessao: 's1', call_id: 'C1', ouvinte: nil, agora: agora)
    end
    expect(JSON.parse(Base64.urlsafe_decode64(principal.split('.').first))).to eq('v' => 1, 's' => 's1', 'c' => 'C1', 'exp' => 1_800_000_100)
  end

  it 'recusa sem o segredo: as ligações pelo painel ficam desligadas' do
    with_modified_env(C2Y_CALLS_WS_SECRET: '') do
      expect(described_class.configurado?).to be(false)
      expect { described_class.emitir(sessao: 's1', call_id: 'C1') }.to raise_error(described_class::SemSegredo)
      expect { described_class.emitir_ouvinte(sessao: 's1', call_id: 'C1', ouvinte: 'u1') }.to raise_error(described_class::SemSegredo)
    end
    # O motor exige 32 ou mais: com menos, o áudio fecharia com 4403.
    with_modified_env(C2Y_CALLS_WS_SECRET: 'x' * 31) { expect(described_class.configurado?).to be(false) }
  end
end
