require 'rails_helper'

# #4260 — o que o celular da caixa sabe sobre o nome do contato.
describe Waha::NomeNaAgenda do
  let(:account) { create(:account) }
  let(:channel) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1' }) }
  let(:contact) { create(:contact, account: account, name: 'Tonho', phone_number: '+5511900000001') }
  let(:client) { instance_double(Waha::Client) }
  let(:celular) { described_class.new(contact: contact, inbox: channel.inbox, client: client) }

  before { allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new) }

  it 'traz a agenda, o perfil e quem pôs o nome, e não consulta de novo logo depois' do
    allow(client).to receive(:contact).and_return('name' => ' Marina  Duarte ', 'pushname' => 'Mari')

    2.times { expect(celular.ler.to_a).to eq(['Marina Duarte', 'Mari', :equipe]) }
    expect(client).to have_received(:contact).once
  end

  it 'quem espera o primeiro nome não lê o vazio guardado' do
    allow(client).to receive(:contact).and_return({ 'name' => '', 'pushname' => '' }, { 'pushname' => 'Mari' })
    celular.ler

    expect([celular.ler.perfil, celular.ler(de_novo: true).perfil]).to eq([nil, 'Mari'])
  end

  describe '.outras' do
    let(:conversou) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's2' }).inbox }
    let(:nunca) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's0' }).inbox }

    before do
      [nunca, conversou, create(:channel_api).inbox]
      create(:contact_inbox, contact: contact, inbox: conversou)
    end

    it 'são os outros celulares da conta, primeiro o da caixa em que o contato conversou, lidos só até onde precisa' do
      lidos = []
      leituras = described_class.outras(contact, channel.inbox) { |outro| lidos.push(outro.sessao).last }

      expect(leituras.first).to eq('s2')
      expect(lidos).to eq(%w[s2])
      expect(leituras.to_a).to eq(%w[s2 s0])
    end

    it 'sem resposta é dúvida só na caixa em que o contato conversou' do
      expect(described_class.outras(contact, channel.inbox) { nil }.to_a).to eq([nil])
    end
  end

  it 'o telefone na agenda não é nome' do
    allow(client).to receive(:contact).and_return('name' => '+5511900000001', 'pushname' => '')

    expect(celular.ler.to_a).to eq([nil, nil, nil])
  end

  it 'para o painel, a falha vira nil e o celular não é consultado de novo por um minuto' do
    allow(client).to receive(:contact).and_raise(Waha::Client::Error.new('x', status: 500))

    2.times { expect(celular.ler_para_o_painel).to be_nil }
    expect(client).to have_received(:contact).once
  end

  it 'caixa sem celular não tem sessão, e a híbrida usa a da conexão' do
    oficial = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
    expect(described_class.sessao_de(oficial)).to be_nil
    expect(described_class.sessao_de(create(:inbox, account: account))).to be_nil

    WhatsappHybrid::Connection.create!(account: account, inbox: oficial, session_name: 'hybrid-1', status: 'connected',
                                       risk_accepted_at: Time.current)
    expect(described_class.sessao_de(oficial)).to eq('hybrid-1')
  end
end
