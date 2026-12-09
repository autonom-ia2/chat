require 'rails_helper'

# #3509: os avisos do motor que chegam antes de o painel gravar a ligação feita.
describe Waha::Ligacoes::AvisosDeSaida do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:chave) { described_class.chave(inbox.id, 'M1') }

  after { Redis::Alfred.delete(chave) }

  it 'guarda em ordem, sem o número do cliente, e some sozinho depois de um tempo' do
    described_class.guardar(inbox, { 'id' => 'M1', 'status' => 'in_progress', 'from' => '5511900000001@c.us' })
    described_class.guardar(inbox, { 'id' => 'M1', 'status' => 'completed' })

    guardados = Redis::Alfred.lrange(chave).map { |aviso| JSON.parse(aviso) }
    expect(guardados.pluck('status')).to eq(%w[in_progress completed])
    expect(guardados.first).not_to have_key('from')
    expect(Redis::Alfred.ttl(chave)).to be_between(1, described_class::TTL)
  end

  it 'aplica cada aviso uma vez, na ordem em que chegaram' do
    described_class.guardar(inbox, { 'id' => 'M1', 'status' => 'in_progress' })
    described_class.guardar(inbox, { 'id' => 'M1', 'status' => 'completed' })
    aplicados = []
    allow(Waha::Ligacoes::Status).to receive(:new) do |inbox:, evento:|
      aplicados << [inbox.id, evento['status']]
      instance_double(Waha::Ligacoes::Status, perform: nil)
    end

    described_class.aplicar!(inbox, 'M1')
    described_class.aplicar!(inbox, 'M1')

    expect(aplicados).to eq([[inbox.id, 'in_progress'], [inbox.id, 'completed']])
  end
end
