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

  it 'recusa sem o segredo: as ligações pelo painel ficam desligadas' do
    with_modified_env(C2Y_CALLS_WS_SECRET: '') do
      expect(described_class.configurado?).to be(false)
      expect { described_class.emitir(sessao: 's1', call_id: 'C1') }.to raise_error(described_class::SemSegredo)
    end
    # O motor exige 32 ou mais: com menos, o áudio fecharia com 4403.
    with_modified_env(C2Y_CALLS_WS_SECRET: 'x' * 31) { expect(described_class.configurado?).to be(false) }
  end
end
