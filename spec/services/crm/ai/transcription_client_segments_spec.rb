require 'rails_helper'

# #3508: os trechos com tempo da ligação gravada só existem no whisper-1, qualquer que seja o CRM_AI_TRANSCRIBE_MODEL.
RSpec.describe Crm::Ai::TranscriptionClient do
  let(:audio) { instance_double(OpenAI::Audio) }

  before do
    allow(OpenAI::Client).to receive(:new).and_return(instance_double(OpenAI::Client, audio: audio))
    allow(audio).to receive(:transcribe).and_return('segments' => [])
  end

  it 'pede os trechos ao whisper-1, em verbose_json, com o tempo de cada palavra' do
    stub_const('Crm::Ai::Config::TRANSCRIBE_MODEL', 'gpt-4o-mini-transcribe')

    described_class.new(credential: { api_key: 'sk-da-conta' }).transcribe_segments(Rails.root.join('spec/assets/sample.ogg').to_s)

    expect(audio).to have_received(:transcribe)
      .with(parameters: hash_including(model: 'whisper-1', response_format: 'verbose_json', timestamp_granularities: %w[word segment]))
  end
end
