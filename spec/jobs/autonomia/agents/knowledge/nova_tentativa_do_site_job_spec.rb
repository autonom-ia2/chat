require 'rails_helper'

# #3543 — a página do site que não abriu é tentada de novo sozinha, uma vez. Se continua sem abrir, a pessoa decide (a tela
# mostra o cartão), sem reler o site; se abriu, o site é lido de novo inteiro.
RSpec.describe Autonomia::Agents::Knowledge::NovaTentativaDoSiteJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:agent) { Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'support') }
  let(:caiu) { [{ 'titulo' => nil, 'url' => 'https://93.184.216.34/contato' }] }
  let(:source) do
    Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'link', reference: 'https://93.184.216.34/',
                                      status: :ready, sync_token: 'leitura-1',
                                      metadata: { 'site' => { 'caiu' => caiu, 'nova_tentativa_em' => Time.current.iso8601 } })
  end
  let(:busca) { instance_double(Autonomia::Agents::Knowledge::Processors::Site::Busca) }

  before { allow(Autonomia::Agents::Knowledge::Processors::Site::Busca).to receive(:new).and_return(busca) }

  def responde(tipo)
    allow(busca).to receive(:pagina).and_return(Autonomia::Agents::Knowledge::Processors::Site::Busca::Resposta.new(tipo: tipo))
  end

  it 'gives up when the page still does not open, without reading the site again' do
    responde(:caiu)

    expect { described_class.perform_now(source.id, 'leitura-1') }.not_to have_enqueued_job(Autonomia::Agents::Knowledge::ProcessJob)

    site = source.reload.metadata['site']
    expect(site).to include('desistiu' => true, 'nova_tentativa_em' => nil, 'caiu' => caiu)
    expect(source).to be_ready
  end

  it 'reads the whole site again, marked as the retry, when the page opens now' do
    responde(:pagina)

    described_class.perform_now(source.id, 'leitura-1')

    source.reload
    expect(source).to be_processing
    expect(source.sync_token).not_to eq('leitura-1')
    expect(source.metadata.dig('site', 'tentativa_sozinha')).to be(true)
    expect(Autonomia::Agents::Knowledge::ProcessJob).to have_been_enqueued.with(source.id, source.sync_token)
  end

  it 'does nothing when the site was read again in the meantime' do
    responde(:caiu)

    described_class.perform_now(source.id, 'leitura-velha')

    expect(busca).not_to have_received(:pagina)
    expect(source.reload.metadata['site']).not_to have_key('desistiu')
  end
end
