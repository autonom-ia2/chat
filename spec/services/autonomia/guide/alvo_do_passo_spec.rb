require 'rails_helper'

RSpec.describe Autonomia::Guide::AlvoDoPasso do
  def alvo(acao, caminho: {}, corpo: {}) = described_class.de(acao, { caminho: caminho, corpo: corpo })

  it 'acha o cliente no caminho e no corpo, também dentro do envelope', :aggregate_failures do
    expect(alvo('POST crm/follow_ups', corpo: { follow_up: { card_id: 7, title: 'Ligar' } })).to eq('card_id' => ['7'])
    expect(alvo('POST crm/cards/:id/move', caminho: { id: '7' }, corpo: { stage_id: 3 })).to eq('id' => ['7'])
    expect(alvo('POST conversa_canal/reacoes', corpo: { 'conversation_id' => 9 })).to eq('conversation_id' => ['9'])
    expect(alvo('POST crm/conversations/:conversation_id/repasse', caminho: { conversation_id: 9 })).to eq('conversation_id' => ['9'])
    expect(alvo('POST crm/cards/bulk', corpo: { card_ids: [2, 1] })).to eq('card_ids' => %w[1 2])
  end

  it 'nada no que não alcança cliente, nem no que só altera', :aggregate_failures do
    expect(alvo('POST labels', corpo: { title: 'vip' })).to be_nil
    expect(alvo('POST crm/pipelines/:id/duplicate', caminho: { id: 1 })).to be_nil
    expect(alvo('PATCH crm/cards/:id', caminho: { id: 7 }, corpo: { contact_id: 2 })).to be_nil
  end

  # #4085: repetir a campanha depois de uma queda mandaria duas vezes.
  it 'a que não aponta cliente mas não tem desfazer vale por ela mesma', :aggregate_failures do
    expect(alvo('POST campaigns', corpo: { title: 'Natal' })).to eq('acao' => ['POST campaigns'])
    expect(alvo('POST email_campaigns/campaigns/:id/schedule', caminho: { id: 7 }))
      .to eq('acao' => ['POST email_campaigns/campaigns/:id/schedule 7'])
  end
end
