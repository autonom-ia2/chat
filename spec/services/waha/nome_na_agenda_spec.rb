require 'rails_helper'

# #4260 — o que o celular da caixa sabe sobre o nome do contato.
describe Waha::NomeNaAgenda do
  let(:account) { create(:account) }
  let(:channel) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1' }) }
  let(:contact) { create(:contact, account: account, name: 'Tonho', phone_number: '+5511900000001') }
  let(:client) { instance_double(Waha::Client) }
  let(:celular) { described_class.new(contact: contact, inbox: channel.inbox, client: client) }

  before do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    liberar_a_vez
  end

  after { liberar_a_vez }

  def liberar_a_vez
    Redis::Alfred.delete('waha:nome_do_contato:ritmo:s1')
  end

  it 'traz a agenda, o perfil e quem pôs o nome, e não consulta de novo logo depois' do
    allow(client).to receive(:contact).and_return('name' => ' Marina  Duarte ', 'pushname' => 'Mari')

    2.times { expect(celular.ler.to_a).to eq(['Marina Duarte', 'Mari', :equipe]) }
    expect(client).to have_received(:contact).once
  end

  it 'quem espera o primeiro nome não lê o vazio guardado' do
    allow(client).to receive(:contact).and_return({ 'name' => '', 'pushname' => '' }, { 'pushname' => 'Mari' })
    celular.ler

    expect([celular.ler.perfil, celular.ler(validade: 0.seconds).perfil]).to eq([nil, 'Mari'])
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

  it 'a resposta fica guardada, com quem pôs o nome naquela hora; quem troca o nome pede uma atual' do
    allow(client).to receive(:contact).and_return({ 'name' => 'Marina' }, { 'name' => 'Ana' })
    celular.ler

    travel_to(6.days.from_now) do
      expect(celular.guardada.to_a).to eq(['Marina', nil, :equipe])
      expect(celular.ler.agenda).to eq('Ana')
    end
  end

  describe 'para o painel' do
    it 'a falha vira nil, e o celular não é consultado de novo por uns minutos' do
      allow(client).to receive(:contact).and_raise(Waha::Client::Error.new('x', status: 500))

      2.times do
        expect(celular.consultar_para_o_painel).to be_nil
        liberar_a_vez
      end
      expect(client).to have_received(:contact).once
    end

    it 'duas pessoas na mesma conversa fazem uma consulta só' do
      allow(client).to receive(:contact).and_return('name' => 'Marina')

      expect(celular.consultar_para_o_painel.agenda).to eq('Marina')
      expect(celular.consultar_para_o_painel).to be_nil
      expect(client).to have_received(:contact).once
    end

    it 'celular desconectado não é consultado' do
      allow(client).to receive(:contact)
      Waha::Conexao.create!(account: account, inbox: channel.inbox, conectada_em: 2.days.ago, caiu_em: 1.hour.ago)

      expect(celular.consultar_para_o_painel).to be_nil
      expect(client).not_to have_received(:contact)
    end
  end

  describe 'a caixa cujo celular conhece o contato' do
    let(:site) { create(:inbox, account: account) }

    it 'é a da conversa; no site, a do WhatsApp em que ele conversou por último, de preferência conectada' do
      expect(described_class.caixa_do_celular(contact, site)).to be_nil

      antiga, recente = %w[s2 s3].map do |sessao|
        create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => sessao }).inbox
      end
      [antiga, recente].each { |caixa| create(:contact_inbox, contact: contact, inbox: caixa) }
      expect(described_class.caixa_do_celular(contact, channel.inbox)).to eq(channel.inbox)
      expect(described_class.caixa_do_celular(contact, site)).to eq(recente)

      create(:conversation, account: account, contact: contact, inbox: antiga)
      expect(described_class.caixa_do_celular(contact, site)).to eq(antiga)
      create(:conversation, account: account, contact: contact, inbox: recente).update!(last_activity_at: 1.hour.from_now)
      expect(described_class.caixa_do_celular(contact, site)).to eq(recente)

      Waha::Conexao.create!(account: account, inbox: recente, conectada_em: 2.days.ago, caiu_em: 1.hour.ago)
      expect(described_class.caixa_do_celular(contact, site)).to eq(antiga)
    end
  end

  it 'a híbrida lida com o celular de outro número não é consultada; com o da caixa, é' do
    oficial = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', phone_number: '+5511911110000',
                                        sync_templates: false, validate_provider_config: false).inbox
    conexao = WhatsappHybrid::Connection.create!(account: account, inbox: oficial, session_name: 's1', status: 'connected',
                                                 connected_phone: '5511922220000', risk_accepted_at: Time.current)
    allow(client).to receive(:contact).and_return('name' => 'Tonho Primo')
    hibrida = -> { described_class.new(contact: contact, inbox: Inbox.find(oficial.id), client: client).consultar_para_o_painel }

    expect(hibrida.call).to be_nil
    expect(client).not_to have_received(:contact)

    conexao.update!(connected_phone: '5511911110000')
    expect(hibrida.call.agenda).to eq('Tonho Primo')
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
