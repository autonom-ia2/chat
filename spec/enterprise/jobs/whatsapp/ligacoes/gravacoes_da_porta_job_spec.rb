require 'rails_helper'

# #3759: as gravações que esperam na porta oficial.
describe Whatsapp::Ligacoes::GravacoesDaPortaJob do
  let(:lista) { 'http://porta:8090/gravacoes' }
  let(:url) { 'http://porta:8090' }
  let(:evento) { { 'id' => 'wacid.1', 'status' => 'ready', 'sha256' => 'a' * 64 } }
  let!(:call) { create(:call, provider: :whatsapp, provider_call_id: 'wacid.1', status: 'completed') }

  around do |example|
    with_modified_env(PORTA_OFICIAL_URL: url, PORTA_OFICIAL_API_SEGREDO: 'segredo-da-api-de-teste-com-32-caracteres',
                      PORTA_OFICIAL_AUDIO_SEGREDO: 'segredo-do-audio-de-teste-com-32-caracteres') { example.run }
  end

  after { Redis::Alfred.delete(Whatsapp::Ligacoes::SaudeDaPorta::CHAVE) }

  it 'manda guardar cada gravação da lista, e pula a ligação que o painel não tem' do
    stub_request(:get, lista).to_return(status: 200, body: { recordings: [evento, evento.merge('id' => 'wacid.9')], health: {} }.to_json)

    expect { described_class.perform_now }
      .to have_enqueued_job(Whatsapp::Ligacoes::GravacaoDaPortaJob).with(call.id, evento).once
  end

  it 'a porta fora do ar, ou a versão que ainda não grava: nada a fazer, e a porta não cai por isso' do
    stub_request(:get, lista).to_raise(Errno::ECONNREFUSED)
    expect { described_class.perform_now }.not_to have_enqueued_job(Whatsapp::Ligacoes::GravacaoDaPortaJob)

    stub_request(:get, lista).to_return(status: 404)
    expect { described_class.perform_now }.not_to have_enqueued_job(Whatsapp::Ligacoes::GravacaoDaPortaJob)
    expect(Whatsapp::Ligacoes::SaudeDaPorta.no_ar?).to be(true)
  end

  it 'sem a porta na instalação, não pergunta nada' do
    with_modified_env(PORTA_OFICIAL_URL: '') { described_class.perform_now }

    expect(a_request(:get, lista)).not_to have_been_made
  end

  describe '.depois_da_ligacao' do
    it 'busca a gravação da ligação que a agente atendeu' do
      call.merge_meta!('agente_ia' => 7)

      expect { described_class.depois_da_ligacao(call) }.to have_enqueued_job(described_class)
    end

    it 'não busca na ligação da equipe, na caixa que não grava, nem sem a porta' do
      expect { described_class.depois_da_ligacao(call) }.not_to have_enqueued_job(described_class)

      call.merge_meta!('agente_ia' => 7)
      with_modified_env(PORTA_OFICIAL_URL: '') do
        expect { described_class.depois_da_ligacao(call) }.not_to have_enqueued_job(described_class)
      end
      call.update!(recording_enabled: false)
      expect { described_class.depois_da_ligacao(call) }.not_to have_enqueued_job(described_class)
    end
  end
end
