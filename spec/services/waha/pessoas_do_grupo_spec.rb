require 'rails_helper'

# #3329 — quem aparece na lista de marcar do grupo, e com que nome. Pessoas, números e códigos são inventados.
describe Waha::PessoasDoGrupo do
  let(:account) { create(:account) }
  let(:channel) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => '5511990000000' }) }
  let(:grupo) { create(:contact, account: account, name: 'Grupo', identifier: '120363000000000001@g.us') }
  let(:conversation) { create(:conversation, account: account, inbox: channel.inbox, contact: grupo) }
  let(:motor) { instance_double(Waha::Client) }

  before { allow(ConversaCanal::ClienteDoMotor).to receive(:para).with(channel).and_return(motor) }

  def cliente_real
    Waha::Client.new(config: class_double(Waha::Config, api_url: 'https://waha.example', api_key: 'chave'))
  end

  def no_motor(participantes, agenda = [])
    allow(motor).to receive_messages(group_participants: participantes, contacts: agenda)
  end

  def pelo_lid(numero, telefone = nil, role: 'participant')
    { 'id' => "10000000000000#{numero}@lid", 'pn' => telefone && "#{telefone}@c.us", 'role' => role }
  end

  def lista
    described_class.new(conversation).lista
  end

  def nomes
    lista.pluck(:name)
  end

  it 'lê o grupo e a agenda uma vez cada, com os dois prazos abaixo dos 8 s da tela' do
    no_motor([pelo_lid(1, '5511900000001'), pelo_lid(2, '5511900000002')])

    lista

    expect(motor).to have_received(:group_participants).once.with(session: '5511990000000', group_id: '120363000000000001@g.us',
                                                                  timeout: described_class::PRAZO_DO_GRUPO)
    expect(motor).to have_received(:contacts).once.with(session: '5511990000000', timeout: described_class::PRAZO_DA_AGENDA)
    expect(described_class::PRAZO_DO_GRUPO + described_class::PRAZO_DA_AGENDA).to be < 8
  end

  it 'vale o nome do contato no painel, depois o da agenda, depois o do perfil' do
    create(:contact, account: account, name: 'Ana Souza', phone_number: '+5511900000001')
    no_motor([pelo_lid(1, '5511900000001'), pelo_lid(2, '5511900000002'), pelo_lid(3, '5511900000003')],
             [{ 'id' => '5511900000001@c.us', 'name' => 'Ana da agenda', 'pushname' => 'aninha' },
              { 'id' => '5511900000002@c.us', 'name' => 'Bruno da agenda', 'pushname' => 'bru' },
              { 'id' => '5511900000003@c.us', 'name' => '', 'pushname' => 'Carla do perfil' }])

    expect(nomes).to eq(['Ana Souza', 'Bruno da agenda', 'Carla do perfil'])
    expect(lista.first).to eq(id: '100000000000001@lid', name: 'Ana Souza', phone_number: '+5511900000001')
  end

  it 'nome que ninguém escreveu não conta: o código, o próprio telefone e o que não aparece na tela' do
    create(:contact, account: account, name: '5511900000001@c.us', phone_number: '+5511900000001')
    no_motor([pelo_lid(1, '5511900000001'), pelo_lid(2, '5511900000002'), pelo_lid(3, '5511900000003')],
             [{ 'id' => '5511900000001@c.us', 'name' => 'Ana da agenda' },
              { 'id' => '5511900000002@c.us', 'name' => '+55 11 90000-0002', 'pushname' => Waha::QuemFalouNoGrupo::INVISIVEIS.first }])

    expect(nomes).to eq(['Ana da agenda', nil, nil])
    expect(lista.pluck(:phone_number)).to eq(['+5511900000001', '+5511900000002', '+5511900000003'])
  end

  describe 'o nome que o conector gravou nas mensagens do grupo (#3743)' do
    def falou(quem, texto = 'oi', conversa: conversation, **extras)
      create(:message, account: account, conversation: conversa, inbox: conversa.inbox, message_type: :incoming,
                       content: "👥 *#{quem}*\n\n#{texto}", **extras)
    end

    it 'quem só tem o código, sem telefone, contato nem agenda, aparece com o nome da mensagem mais recente' do
      falou('Dani Antigo (100000000000001@lid)')
      falou('Dani Lima (100000000000001@lid)')
      no_motor([pelo_lid(1)])

      expect(lista).to eq([{ id: '100000000000001@lid', name: 'Dani Lima', phone_number: nil }])
    end

    it 'lê também as conversas antigas do mesmo grupo, e a mais nova vale' do
      antiga = create(:conversation, account: account, inbox: channel.inbox, contact: grupo)
      falou('Fabi Antiga (100000000000006@lid)', conversa: antiga)
      falou('Gil (100000000000007@lid)', conversa: antiga)
      falou('Fabi Nova (100000000000006@lid)')
      no_motor([pelo_lid(6), pelo_lid(7)])

      expect(nomes).to eq(['Fabi Nova', 'Gil'])
    end

    it 'o painel e a agenda guardam o nome, mas vale o que a conversa mostra, com o guardado em salvo_como' do
      create(:contact, account: account, name: 'Ana do painel', phone_number: '+5511900000001')
      falou('Ana da mensagem (100000000000001@lid)')
      falou('Bruno da mensagem (100000000000002@lid)')
      no_motor([pelo_lid(1, '5511900000001'), pelo_lid(2, '5511900000002')],
               [{ 'id' => '5511900000002@c.us', 'name' => 'Bruno da agenda' }])

      expect(lista.map { |pessoa| pessoa.values_at(:name, :salvo_como) })
        .to eq([['Ana da mensagem', 'Ana do painel'], ['Bruno da mensagem', 'Bruno da agenda']])
    end

    it 'quando o painel tem outro nome, vale o da conversa, e o do painel vai em salvo_como' do
      create(:contact, account: account, name: 'Marcos Antigo', phone_number: '+5511900000001')
      create(:contact, account: account, name: 'Bia Souza', phone_number: '+5511900000002')
      create(:contact, account: account, name: 'Caio', phone_number: '+5511900000003')
      falou('Ciro Lima (100000000000001@lid)')
      falou('bia souza (100000000000002@lid)')
      falou('5511900000003 (100000000000003@lid)')
      falou('Dani (100000000000004@lid)')
      no_motor([pelo_lid(1, '5511900000001'), pelo_lid(2, '5511900000002'), pelo_lid(3, '5511900000003'), pelo_lid(4)])

      expect(lista).to eq([
                            { id: '100000000000001@lid', name: 'Ciro Lima', phone_number: '+5511900000001',
                              salvo_como: 'Marcos Antigo' },
                            { id: '100000000000002@lid', name: 'Bia Souza', phone_number: '+5511900000002' },
                            { id: '100000000000003@lid', name: 'Caio', phone_number: '+5511900000003' },
                            { id: '100000000000004@lid', name: 'Dani', phone_number: nil }
                          ])
    end

    it 'sem nome guardado, vale o da conversa, e o do perfil não vira salvo_como: vai só para a busca' do
      falou('Juliana Prado (100000000000001@lid)')
      no_motor([pelo_lid(1)], [{ 'id' => '100000000000001@lid', 'pushname' => 'Ju' }])

      expect(lista).to eq([{ id: '100000000000001@lid', name: 'Juliana Prado', phone_number: nil, nome_no_grupo: 'Ju' }])
    end

    it 'o nome da agenda também é guardado: vale o da conversa quando é outro' do
      falou('Juliana Prado (5511900000001@c.us)')
      no_motor([pelo_lid(1, '5511900000001')], [{ 'id' => '5511900000001@c.us', 'name' => 'Ju da loja' }])

      expect(lista).to eq([{ id: '100000000000001@lid', name: 'Juliana Prado', phone_number: '+5511900000001',
                             salvo_como: 'Ju da loja' }])
    end

    it 'o da conversa que já está no guardado, palavra por palavra, sem acento nem pontuação, fica só para a busca' do
      create(:contact, account: account, name: 'Maria de Souza', phone_number: '+5511900000001')
      create(:contact, account: account, name: 'Anabela Costa', phone_number: '+5511900000002')
      create(:contact, account: account, name: 'Críscian Lima', phone_number: '+5511900000003')
      falou('Maria Souza (100000000000001@lid)')
      falou('Ana (100000000000002@lid)')
      falou('CRISCIAN! (100000000000003@lid)')
      no_motor([pelo_lid(1, '5511900000001'), pelo_lid(2, '5511900000002'), pelo_lid(3, '5511900000003')])

      expect(lista).to eq([
                            { id: '100000000000001@lid', name: 'Maria de Souza', phone_number: '+5511900000001',
                              nome_no_grupo: 'Maria Souza' },
                            { id: '100000000000002@lid', name: 'Ana', phone_number: '+5511900000002', salvo_como: 'Anabela Costa' },
                            { id: '100000000000003@lid', name: 'Críscian Lima', phone_number: '+5511900000003',
                              nome_no_grupo: 'CRISCIAN!' }
                          ])
    end

    it 'não vale a linha sem nome, a nota, a mensagem enviada nem a de outro grupo' do
      outro_grupo = create(:conversation, account: account, inbox: channel.inbox,
                                          contact: create(:contact, account: account, identifier: '120363000000000002@g.us'))
      falou('100000000000001@lid')
      falou('De outro grupo (100000000000001@lid)', conversa: outro_grupo)
      falou('Nota (100000000000001@lid)', private: true)
      falou('Enviada (100000000000001@lid)', message_type: :outgoing)
      no_motor([pelo_lid(1, '5511900000001')])

      expect(lista).to eq([{ id: '100000000000001@lid', name: nil, phone_number: '+5511900000001' }])
    end

    it 'entre o código e o telefone da mesma pessoa, vale a mensagem mais recente' do
      falou('Hel (100000000000008@lid)')
      falou('Helena Souza (5511900000008@c.us)')
      no_motor([pelo_lid(8, '5511900000008')])

      expect(nomes).to eq(['Helena Souza'])
    end

    it 'acha pelo telefone quando a mensagem veio com ele, em qualquer formato do código' do
      falou('Carla (5511900000003@s.whatsapp.net)')
      falou('Davi (100000000000004:12@lid)')
      no_motor([pelo_lid(3, '5511900000003'), pelo_lid(4)])

      expect(nomes).to eq(%w[Carla Davi])
    end
  end

  it 'a agenda que guardou a pessoa só pelo código também vale (#3743)' do
    no_motor([pelo_lid(1)], [{ 'id' => '100000000000001@lid', 'pushname' => 'Eva do perfil' }])

    expect(lista).to eq([{ id: '100000000000001@lid', name: 'Eva do perfil', phone_number: nil }])
  end

  it 'acha o contato do painel pelo código, e pelo telefone com ou sem o nono dígito' do
    create(:contact, account: account, name: 'Ana', phone_number: '+5511900000001',
                     custom_attributes: { 'waha_whatsapp_lid' => '100000000000001@lid' })
    create(:contact, account: account, name: 'Bruno', phone_number: '+5511999990002')
    create(:contact, account: account, name: 'Carla', phone_number: '+551199990003')
    create(:contact, name: 'De outra conta', phone_number: '+5511900000004')
    no_motor([pelo_lid(1), pelo_lid(2, '551199990002'), pelo_lid(3, '5511999990003'), pelo_lid(4, '5511900000004')])

    expect(lista).to eq([{ id: '100000000000001@lid', name: 'Ana', phone_number: '+5511900000001' },
                         { id: '100000000000002@lid', name: 'Bruno', phone_number: '+551199990002' },
                         { id: '100000000000003@lid', name: 'Carla', phone_number: '+5511999990003' },
                         { id: '100000000000004@lid', name: nil, phone_number: '+5511900000004' }])
  end

  it 'ficam fora a própria caixa, quem saiu, quem não tem nome nem telefone e o código que o conector não marca' do
    no_motor([pelo_lid(1, '5511900000001'), pelo_lid(2, '551190000000'), { 'id' => '5511990000000@c.us', 'role' => 'admin' },
              pelo_lid(3, '5511900000003', role: 'left'), pelo_lid(4), { 'id' => '123@lid', 'pn' => '5511900000005@c.us' }])

    expect(lista.pluck(:id)).to eq(['100000000000001@lid'])
  end

  it 'a própria caixa está em `todas`, com o nome dela no painel, para a mensagem que a marca' do
    channel.inbox.update!(name: 'Vendas')
    no_motor([pelo_lid(1, '5511900000001'), pelo_lid(2, '5511990000000')])

    expect(described_class.new(conversation).todas.last)
      .to eq(id: '100000000000002@lid', name: 'Vendas', phone_number: '+5511990000000', da_caixa: true)
  end

  it 'grupo que ainda usa telefone: o código é o telefone' do
    no_motor([{ 'id' => '5511900000001@c.us', 'pn' => nil, 'role' => 'participant' }], [{ 'id' => '5511900000001@c.us', 'name' => 'Ana' }])

    expect(lista).to eq([{ id: '5511900000001@c.us', name: 'Ana', phone_number: '+5511900000001' }])
  end

  describe 'motor com falha' do
    let(:erro) { Waha::Client::Error.new('WAHA GET /api/5511990000000/groups/x -> 500', status: 500) }

    it 'sem os participantes, avisa só com a classe e o status' do
      allow(motor).to receive(:group_participants).and_raise(erro)

      expect { lista }.to raise_error(described_class::SemResposta, 'Waha::Client::Error status=500')
    end

    it 'a conexão que cai no meio conta como sem resposta; na agenda, a lista sai do mesmo jeito' do
      allow(ConversaCanal::ClienteDoMotor).to receive(:para).with(channel).and_return(cliente_real)
      grupo_no_motor = stub_request(:get, 'https://waha.example/api/5511990000000/groups/120363000000000001@g.us/participants/v2')
      grupo_no_motor.to_return(headers: { 'Content-Type' => 'application/json' }, body: [pelo_lid(1, '5511900000001')].to_json)
      stub_request(:get, 'https://waha.example/api/contacts/all?session=5511990000000').to_raise(Errno::ECONNRESET)
      expect(lista.pluck(:phone_number)).to eq(['+5511900000001'])

      grupo_no_motor.to_raise(EOFError)
      expect { lista }.to raise_error(described_class::SemResposta, 'Waha::Client::Timeout status=nil')
    end

    it 'resposta que não é lista conta como sem resposta' do
      no_motor('<html>')

      expect { lista }.to raise_error(described_class::SemResposta, 'resposta String')
    end

    it 'sem a agenda, a lista sai com o painel e os telefones, e nada pessoal vai ao log' do
      create(:contact, account: account, name: 'Ana Souza', phone_number: '+5511900000001')
      allow(Rails.logger).to receive(:warn)
      allow(motor).to receive(:group_participants).and_return([pelo_lid(1, '5511900000001'), pelo_lid(2, '5511900000002')])
      allow(motor).to receive(:contacts).and_raise(erro)

      expect(nomes).to eq(['Ana Souza', nil])
      expect(Rails.logger).to have_received(:warn).with('[waha] pessoas do grupo sem a agenda: Waha::Client::Error status=500').once
    end
  end

  describe 'a lista guardada por 5 minutos' do
    let(:cache) { ActiveSupport::Cache::MemoryStore.new }

    before { allow(Rails).to receive(:cache).and_return(cache) }

    it 'não pergunta de novo, nem mistura um grupo com outro' do
      no_motor([pelo_lid(1, '5511900000001')])
      outro = create(:conversation, account: account, inbox: channel.inbox,
                                    contact: create(:contact, account: account, identifier: '120363000000000002@g.us'))

      2.times { expect(lista.size).to eq(1) }
      expect(motor).to have_received(:group_participants).once
      described_class.new(outro).lista
      expect(motor).to have_received(:group_participants).twice
    end

    it 'sem a agenda não guarda, para a próxima vez trazer os nomes' do
      no_motor([pelo_lid(1, '5511900000001')])
      allow(motor).to receive(:contacts).and_raise(Waha::Client::Timeout, 'sem resposta')
      expect(nomes).to eq([nil])
      expect(described_class.new(conversation)).not_to be_completa

      allow(motor).to receive(:contacts).and_return([{ 'id' => '5511900000001@c.us', 'name' => 'Ana' }])
      expect(nomes).to eq(['Ana'])
      expect(described_class.new(conversation)).to be_completa
    end
  end

  it 'os endereços do motor são os da documentação' do
    cliente = cliente_real
    json = { status: 200, headers: { 'Content-Type' => 'application/json' }, body: '[]' }
    grupo_no_motor = stub_request(:get, 'https://waha.example/api/5511990000000/groups/120363000000000001@g.us/participants/v2').to_return(json)
    agenda = stub_request(:get, 'https://waha.example/api/contacts/all?session=5511990000000').to_return(json)

    expect(cliente.group_participants(session: '5511990000000', group_id: '120363000000000001@g.us')).to eq([])
    expect(cliente.contacts(session: '5511990000000')).to eq([])
    expect([grupo_no_motor, agenda]).to all(have_been_requested.once)
  end

  # O Net::HTTP repete sozinho o GET que estoura o prazo: 4 s viravam 8 s, e a tela desistia antes.
  it 'cada leitura no motor é tentada uma vez só, para o prazo valer' do
    cliente = cliente_real
    allow(HTTParty).to receive(:get).and_return(instance_double(HTTParty::Response, success?: true, parsed_response: []))

    cliente.group_participants(session: '5511990000000', group_id: '120363000000000001@g.us', timeout: 4)
    cliente.contacts(session: '5511990000000', timeout: 3)

    [4, 3].each { |prazo| expect(HTTParty).to have_received(:get).once.with(anything, hash_including(timeout: prazo, max_retries: 0)) }
  end
end
