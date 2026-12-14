require 'rails_helper'

# #1487: aviso de mesmo número ligado em outra caixa WhatsApp API comum (WAHA) da conta, só com a sessão viva no motor.
describe WhatsappHybrid::SameNumberInboxes do
  let(:account) { create(:account) }
  let(:client) { instance_double(Waha::Client) }
  let(:service) { described_class.new(account_id: account.id, phone: '+5511999993846', client: client) }
  let(:engine) { [] }

  before { allow(client).to receive(:list_sessions) { engine } }

  def waha_inbox(session, name:, target: account, provider: 'waha')
    api = Channel::Api.create!(account: target, additional_attributes: { 'provider' => provider, 'session' => session })
    create(:inbox, account: target, channel: api, name: name)
  end

  def live(name, status: 'WORKING', phone: nil)
    { 'name' => name, 'status' => status, 'me' => (phone && { 'id' => "#{phone}@c.us" }) }.compact
  end

  it 'lists the WhatsApp API inbox whose live session is on the same number' do
    vendas = waha_inbox('5511999993846', name: 'Vendas WhatsApp')
    engine << live('5511999993846', phone: '5511999993846')

    expect(service.inboxes).to eq([{ id: vendas.id, nome: 'Vendas WhatsApp', ultima_conversa_em: nil }])
  end

  it 'tells when each inbox had its last conversation, in one query for all of them (#3886)' do
    loja = waha_inbox('5511999993846', name: 'Loja')
    parada = waha_inbox('551199993846', name: 'Parada')
    engine.push(live('5511999993846'), live('551199993846'))
    create(:conversation, account: account, inbox: loja, last_activity_at: Time.zone.parse('2026-12-01 10:00:00'))
    create(:conversation, account: account, inbox: loja, last_activity_at: Time.zone.parse('2026-12-10 09:30:00'))

    consultas = []
    contar = ->(*, payload) { consultas << payload[:sql] if payload[:sql].include?('"conversations"') }
    resultado = ActiveSupport::Notifications.subscribed(contar, 'sql.active_record') { service.inboxes }

    expect(resultado).to contain_exactly(
      { id: loja.id, nome: 'Loja', ultima_conversa_em: Time.zone.parse('2026-12-10 09:30:00').iso8601 },
      { id: parada.id, nome: 'Parada', ultima_conversa_em: nil }
    )
    expect(consultas.size).to eq(1)
  end

  it 'treats the old format without the 9 as the same number' do
    sem_o_nove = waha_inbox('551199993846', name: 'Sem o nove')
    engine << live('551199993846', status: 'SCAN_QR_CODE')

    expect(service.inboxes).to eq([{ id: sem_o_nove.id, nome: 'Sem o nove', ultima_conversa_em: nil }])
  end

  it 'compares by the phone the engine reports, for migrated sessions with another name' do
    migrada = waha_inbox('comercial-antigo', name: 'Migrada')
    engine << live('comercial-antigo', status: 'STARTING', phone: '551199993846')

    expect(service.inboxes).to eq([{ id: migrada.id, nome: 'Migrada', ultima_conversa_em: nil }])
  end

  it 'does not warn about an old inbox whose session is stopped, failed or gone from the engine' do
    waha_inbox('5511999993846', name: 'Parada')
    waha_inbox('551199993846', name: 'Apagada no motor')
    engine << live('5511999993846', status: 'STOPPED')

    expect(service.inboxes).to be_empty
  end

  it 'ignores other numbers, other providers and other accounts' do
    waha_inbox('5511988887777', name: 'Outro número')
    waha_inbox('5511999993846', name: 'Evolution', provider: 'evolution')
    waha_inbox('5511999993846', name: 'Outra conta', target: create(:account))
    engine.push(live('5511988887777'), live('5511999993846'))

    expect(service.inboxes).to be_empty
  end

  it 'shows no warning when the engine does not answer' do
    waha_inbox('5511999993846', name: 'Vendas WhatsApp')
    allow(client).to receive(:list_sessions).and_raise(Waha::Client::Timeout, 'timeout')

    expect(service.inboxes).to be_empty
  end

  it 'waits little for the engine, and does not ask again right after it did not answer (#3388)' do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    waha_inbox('5511999993846', name: 'Vendas WhatsApp')
    allow(client).to receive(:list_sessions).and_raise(Waha::Client::Timeout, 'timeout')

    2.times { expect(service.inboxes).to be_empty }
    expect(client).to have_received(:list_sessions).with(timeout: 5, max_retries: 0).once
  end

  it 'does not ask the engine when the account has no WhatsApp API inbox' do
    expect(service.inboxes).to be_empty
    expect(client).not_to have_received(:list_sessions)
  end

  describe '.canonical' do
    it 'drops the extra 9 only before a mobile digit (6 to 9)' do
      expect(described_class.canonical('5511999993846')).to eq('551199993846')
      expect(described_class.canonical('5511969993846')).to eq('551169993846')
      expect(described_class.canonical('5511953334444')).to eq('5511953334444')
    end

    # #3407: a caixa WAHA pode ser de um fixo. Ele não vira o mesmo número que um celular com os mesmos oito dígitos.
    it 'keeps a Brazilian landline apart from the mobile with the same last digits' do
      expect(described_class.canonical('551135551234')).to eq('551135551234')
      expect(described_class.canonical('5511935551234')).not_to eq(described_class.canonical('551135551234'))
    end

    it 'keeps numbers outside Brazil as they are' do
      expect(described_class.canonical('+1 (415) 955-0123')).to eq('14159550123')
    end
  end
end
