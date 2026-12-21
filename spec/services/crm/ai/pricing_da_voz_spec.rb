require 'rails_helper'

RSpec.describe Crm::Ai::PricingDaVoz do
  let(:usage) do
    {
      'input_tokens' => 1500, 'output_tokens' => 400,
      'input_token_details' => {
        'text_tokens' => 1000, 'audio_tokens' => 500, 'cached_tokens' => 300,
        'cached_tokens_details' => { 'text_tokens' => 200, 'audio_tokens' => 100 }
      },
      'output_token_details' => { 'text_tokens' => 100, 'audio_tokens' => 300 }
    }
  end

  it 'prices text and audio of a Realtime response at their own rates, with the cache split by type' do
    # texto: 800*4 + 200*0.4 + 100*24 = 5680; áudio: 400*32 + 100*0.4 + 300*64 = 32040
    expect(described_class.cost(model: 'gpt-realtime-2.1', usage: usage)).to be_within(1e-9).of(0.03772)
  end

  it 'without the cache split by type, counts the cached total as text' do
    sem_detalhe = usage.deep_dup
    sem_detalhe['input_token_details'].delete('cached_tokens_details')
    # texto: 700*4 + 300*0.4 + 100*24 = 5320; áudio: 500*32 + 300*64 = 35200
    expect(described_class.cost(model: 'gpt-realtime-2.1', usage: sem_detalhe)).to be_within(1e-9).of(0.04052)
  end

  it 'without the split, the cache beyond the text tokens goes to audio, never more cache than input of a type' do
    pouco_texto = { 'input_token_details' => { 'text_tokens' => 100, 'audio_tokens' => 900, 'cached_tokens' => 500 } }
    # texto: 0*4 + 100*0.4 = 40; áudio: 500*32 + 400*0.4 = 16160
    expect(described_class.cost(model: 'gpt-realtime-2.1', usage: pouco_texto)).to be_within(1e-9).of(0.0162)
  end

  it 'prices the live transcription by the minute' do
    expect(described_class.cost(model: 'gpt-realtime-whisper', usage: { type: 'duration', seconds: 90 })).to be_within(1e-9).of(0.0255)
  end

  # #3659 — o GPT-Live cobra por minuto de sessão; o backend das ferramentas dele segue na tabela por token.
  it 'prices the GPT-Live session by the minute' do
    expect(described_class.cost(model: 'gpt-live-1.2', usage: { 'seconds' => 90 })).to be_within(1e-9).of(0.075)
    expect(described_class.cost(model: 'gpt-live-1.1', usage: { 'seconds' => 90 })).to be_within(1e-9).of(0.075)
    expect(described_class.cobra?('gpt-6-sol')).to be(false)
  end

  it 'costs zero for a model out of the table' do
    expect(described_class.cobra?('gpt-realtime-9')).to be(false)
    expect(described_class.cost(model: 'gpt-realtime-9', usage: usage)).to eq(0.0)
  end
end
