require 'rails_helper'

RSpec.describe Instagram::Portas::AbriuOLinkJob do
  let(:account) { create(:account) }
  let(:porta) { create(:instagram_porta, :link, account: account) }

  before do
    account.enable_features!('instagram_portas_de_entrada')
    allow(Instagram::Portas::Chegada).to receive(:abriu!)
  end

  it 'com a porta apagada, sem a pessoa ou com a flag desligada, não faz nada', :aggregate_failures do
    described_class.perform_now(porta.id, 'pessoa-1', 1_766_300_000)
    expect(Instagram::Portas::Chegada).to have_received(:abriu!).with(porta, 'pessoa-1', hora: Time.zone.at(1_766_300_000)).once

    described_class.perform_now(0, 'pessoa-1', 1_766_300_000)
    described_class.perform_now(porta.id, '', 1_766_300_000)
    account.disable_features!('instagram_portas_de_entrada')
    described_class.perform_now(porta.id, 'pessoa-1', 1_766_300_000)
    expect(Instagram::Portas::Chegada).to have_received(:abriu!).once
  end
end
