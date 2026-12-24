require 'rails_helper'

# Abrir a voz do Guia enquanto algo muda em volta (#4086). O caminho normal está no spec da API.
RSpec.describe Autonomia::Guide::Voz::Abertura do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:live) { instance_double(Autonomia::Guide::Voz::SessaoLive) }

  before { allow(Autonomia::Guide::Voz::SessaoLive).to receive(:new).and_return(live) }

  it 'não abre para quem foi excluído enquanto a OpenAI respondia', :aggregate_failures do
    allow(live).to receive(:abrir) do
      User.find(user.id).destroy!
      Autonomia::Guide::Voz::SessaoLive::Aberta.new(id: 'live_9', sdp: 'volta', origem_da_chave: :hook)
    end

    expect { described_class.new(account: account, user: user).perform(sdp: 'oferta') }
      .to raise_error(Autonomia::Guide::Voz::SessaoLive::Falhou, 'pessoa_excluida')
    expect(Autonomia::Guide::SessaoDeVoz.exists?(sessao_id: 'live_9')).to be(false)
  end
end
