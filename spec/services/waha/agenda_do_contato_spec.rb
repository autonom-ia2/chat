require 'rails_helper'

# #1865 — o contato fica na agenda do aparelho antes do envio pelo WhatsApp API, sem sobrescrever o nome do dono.
describe Waha::AgendaDoContato do
  let(:account) { create(:account) }
  let(:client) { instance_double(Waha::Client) }
  let(:contact) { create(:contact, account: account, name: 'Lays Ferreira', phone_number: '+5511913716185') }
  let(:chat_id) { '5511913716185@c.us' }
  let(:chave) { "waha:agenda:sessao-1:#{chat_id}" }
  let(:falha) { "#{chave}:falha" }
  let(:autor) { described_class.new(client: nil, session: 'sessao-1', contact: nil, chat_id: chat_id).send(:chave_do_autor) }

  def limpar_marcas
    [chave, falha, autor].each { |marca| Redis::Alfred.delete(marca) }
  end

  def garantir(contato = contact, **)
    described_class.new(client: client, session: 'sessao-1', contact: contato, **).garantir
  end

  def na_agenda(nome)
    allow(client).to receive(:contact).with(session: 'sessao-1', chat_id: chat_id, timeout: 5).and_return({ 'name' => nome, 'pushname' => 'X' })
  end

  before do
    allow(client).to receive(:upsert_contact)
    allow(Rails.logger).to receive(:info)
    limpar_marcas
  end

  after { limpar_marcas }

  it '404 do motor é falha, nunca agenda vazia: não salva por cima' do
    allow(client).to receive(:contact).and_raise(Waha::Client::NotFound, 'WAHA GET -> 404')

    garantir

    expect(client).not_to have_received(:upsert_contact)
    expect(Redis::Alfred.get(falha)).to be_present
  end

  it 'Redis fora do ar ao gravar a falha não levanta' do
    allow(client).to receive(:contact).and_raise(Waha::Client::Timeout, 'sem resposta')
    allow(Redis::Alfred).to receive(:setex).and_raise(Redis::CannotConnectError)

    expect { garantir }.not_to raise_error
  end

  it 'a_fazer? diz se ainda há o que decidir para este nome' do
    na_agenda('')
    agenda = described_class.new(client: client, session: 'sessao-1', contact: contact)

    expect { agenda.garantir }.to change(agenda, :a_fazer?).from(true).to(false)
  end

  it 'depois de uma falha não tenta de novo a cada mensagem' do
    allow(client).to receive(:contact).and_raise(Waha::Client::Timeout, 'sem resposta')

    2.times { garantir }

    expect(client).to have_received(:contact).once
    expect(Redis::Alfred.ttl(falha)).to be_between(1, described_class::FALHA_TTL)
  end

  it 'a marca no Redis é um HMAC com a chave do app, sem o nome do contato' do
    na_agenda('')

    garantir

    hmac = OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, 'Lays Ferreira')[0, 32]
    expect(Redis::Alfred.get(chave)).to eq("g:#{hmac}")
  end

  it 'salva pelo número quando a agenda não tem o contato, dividindo nome e sobrenome' do
    na_agenda('')

    garantir

    expect(client).to have_received(:upsert_contact)
      .with(session: 'sessao-1', chat_id: chat_id, first_name: 'Lays', last_name: 'Ferreira', timeout: 5)
  end

  it 'manda o nome inteiro em firstName quando não há sobrenome' do
    contact.update!(name: 'Lili')
    na_agenda('')

    garantir

    expect(client).to have_received(:upsert_contact).with(hash_including(first_name: 'Lili', last_name: ''))
  end

  it 'não sobrescreve o nome que o dono salvou no celular' do
    na_agenda('Lays do seguro')

    garantir

    expect(client).not_to have_received(:upsert_contact)
  end

  it 'não lê de novo depois de decidir que o nome é do dono' do
    na_agenda('Lays do seguro')

    2.times { garantir }

    expect(client).to have_received(:contact).once
  end

  it 'não salva quando a agenda já tem o mesmo nome' do
    na_agenda('Lays Ferreira')

    garantir

    expect(client).not_to have_received(:upsert_contact)
  end

  it 'salva uma vez só: a segunda mensagem não consulta o motor' do
    na_agenda('')

    2.times { garantir }

    expect(client).to have_received(:contact).once
    expect(client).to have_received(:upsert_contact).once
  end

  it 'atualiza o nome que nós salvamos quando ele muda no chat2you' do
    na_agenda('')
    garantir
    contact.update!(name: 'Lays Ferreira Souza')
    na_agenda('Lays Ferreira')

    garantir

    expect(client).to have_received(:upsert_contact).with(hash_including(first_name: 'Lays', last_name: 'Ferreira Souza'))
  end

  # #4260: nosso é só o que nós gravamos.
  describe 'nome que o dono digitou' do
    it 'igual ao do chat2you, conta como do dono: não é regravado quando o nome muda no painel' do
      na_agenda('Lays Ferreira')
      garantir
      contact.update!(name: 'Lays Souza')
      garantir

      expect(client).not_to have_received(:upsert_contact)
    end

    it 'a marca antiga não prova que o nome é nosso: na dúvida, não grava no celular' do
      Redis::Alfred.set(chave, "s:#{described_class.new(client: client, session: 'sessao-1', contact: contact).send(:resumo, 'Lays Ferreira')}")
      contact.update!(name: 'Lays Souza')
      na_agenda('Lays Ferreira')

      garantir

      expect(client).not_to have_received(:upsert_contact)
    end

    # A sequência do caso: nós gravamos "Zé", alguém corrigiu o painel, o atendente respondeu e o cliente escreveu no dia seguinte.
    it 'o nome que nós gravamos antes não volta sozinho sobre o que alguém corrigiu, nem depois de um envio ou de a marca vencer' do
      caixa = create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 'sessao-1' }).inbox
      Redis::Alfred.set(chave, "s:#{described_class.new(client: client, session: 'sessao-1', contact: contact).send(:resumo, 'Zé')}")
      contact.update!(name: 'José Carlos')
      allow(client).to receive(:contact).and_return({ 'name' => 'Zé', 'pushname' => '' })
      cliente_escreve = lambda do
        Redis::Alfred.delete('waha:nome_do_contato:ritmo:sessao-1')
        Waha::NomeDoContato.new(contact: Contact.find(contact.id), inbox: caixa, client: client).perform
      end

      garantir
      cliente_escreve.call
      expect(contact.reload.name).to eq('José Carlos')

      Redis::Alfred.delete(chave)
      cliente_escreve.call
      expect(contact.reload.name).to eq('José Carlos')
      expect(client).not_to have_received(:upsert_contact)
    end

    it 'dois celulares que discordam: "Usar este nome" e "Desfazer" não regravam nenhum dos dois' do
      outra = 'waha:agenda:sessao-2:5511913716185@c.us'
      Redis::Alfred.delete(outra)
      na_agenda('Lays Ferreira')
      allow(client).to receive(:contact).with(session: 'sessao-2', chat_id: chat_id, timeout: 5).and_return({ 'name' => 'Lays do Seguro' })
      nos_dois = -> { %w[sessao-1 sessao-2].each { |s| described_class.new(client: client, session: s, contact: contact).garantir } }

      nos_dois.call
      Whatsapp::NomeTrocado.usar(contact, 'Lays do Seguro')
      nos_dois.call
      Whatsapp::NomeTrocado.usar(contact, 'Lays Ferreira')
      nos_dois.call

      expect(client).not_to have_received(:upsert_contact)
      Redis::Alfred.delete(outra)
    end
  end

  it '#origem diz quem pôs o nome na agenda' do
    agenda = described_class.new(client: client, session: 'sessao-1', contact: contact)
    expect(agenda.origem('Lays do Seguro')).to eq(:equipe)

    na_agenda('')
    garantir
    expect([agenda.origem('Lays Ferreira'), agenda.origem('Lays do Seguro')]).to eq(%i[nosso equipe])

    limpar_marcas
    Redis::Alfred.set(chave, "s:#{agenda.send(:resumo, 'Lays Ferreira')}")
    expect(agenda.origem('Lays Ferreira')).to eq(:duvida)

    # A marca antiga venceu sem nenhum envio no meio.
    Redis::Alfred.delete(chave)
    expect(agenda.origem('Lays Ferreira')).to eq(:duvida)
  end

  it 'o dono trocou o nome e depois voltou ao que era nosso: agora é dele, e não é regravado' do
    na_agenda('')
    garantir
    contact.update!(name: 'Lays Souza')
    na_agenda('Lays Loja')
    garantir
    contact.update!(name: 'Lays Lima')
    na_agenda('Lays Ferreira')
    garantir

    expect(client).to have_received(:upsert_contact).once
  end

  it 'a marca venceu: o nome que nós gravamos continua nosso' do
    na_agenda('')
    garantir
    Redis::Alfred.delete(chave)

    expect(described_class.new(client: client, session: 'sessao-1', contact: contact).origem('Lays Ferreira')).to eq(:nosso)
  end

  it 'o motor gravou e a resposta não chegou: o nome é nosso, e o telefone não fica legível na marca que não vence' do
    na_agenda('')
    allow(client).to receive(:upsert_contact).and_raise(Waha::Client::Error, 'tempo esgotado')
    garantir

    expect(described_class.new(client: client, session: 'sessao-1', contact: contact).origem('Lays Ferreira')).to eq(:nosso)
    expect(autor).not_to include(chat_id.delete('^0-9'))
  end

  it 'a falha do motor não apaga de quem é o nome: o que nós gravamos continua nosso e é atualizado depois' do
    na_agenda('')
    garantir
    contact.update!(name: 'Lays Souza')
    allow(client).to receive(:contact).and_raise(Waha::Client::Timeout, 'sem resposta')
    garantir
    Redis::Alfred.delete(falha)
    expect(described_class.new(client: client, session: 'sessao-1', contact: contact).origem('Lays Ferreira')).to eq(:nosso)

    na_agenda('Lays Ferreira')
    garantir
    expect(client).to have_received(:upsert_contact).with(hash_including(last_name: 'Souza'))
  end

  it 'sem a marca do Redis, um nome diferente na agenda conta como do dono' do
    contact.update!(name: 'Lays Ferreira Souza')
    na_agenda('Lays Ferreira')

    garantir

    expect(client).not_to have_received(:upsert_contact)
  end

  it 'ignora contato sem nome e contato cujo nome é o telefone' do
    allow(client).to receive(:contact)
    garantir(create(:contact, account: account, name: '', phone_number: '+5511900000001'))
    garantir(create(:contact, account: account, name: '+55 11 90000-0002', phone_number: '+5511900000002'))

    expect(client).not_to have_received(:contact)
  end

  # #3330: o nome que ninguém escreveu nunca vai para a agenda do celular.
  it 'ignora qualquer nome automático, também o @lid de quem já tem telefone' do
    allow(client).to receive(:contact)
    ['111222333@lid', '5511900000009@c.us', 'WhatsApp contact', 'Contato do WhatsApp'].each_with_index do |nome, i|
      garantir(create(:contact, account: account, name: nome, phone_number: "+551190000001#{i}"))
    end

    expect(client).not_to have_received(:contact)
    expect(client).not_to have_received(:upsert_contact)
  end

  it 'ignora grupo e endereço @lid' do
    allow(client).to receive(:contact)
    garantir(chat_id: '120363000000000000@g.us')
    garantir(chat_id: '189932094144551@lid')

    expect(client).not_to have_received(:contact)
  end

  it 'sem telefone, usa o jid que o conector guardou' do
    sem_fone = create(:contact, account: account, name: 'Ana', phone_number: nil, custom_attributes: { 'waha_whatsapp_jid' => '5511955554444@c.us' })

    expect(described_class.chat_id_de(sem_fone)).to eq('5511955554444@c.us')
  end

  it 'nunca levanta: falha do motor vira log só com a classe' do
    allow(client).to receive(:contact).and_raise(Waha::Client::Timeout, 'WAHA GET /api/contacts sem resposta: segredo')

    expect { garantir }.not_to raise_error
    expect(Rails.logger).to have_received(:info).with("[waha][agenda] contato não salvo session=sessao-1 contact=#{contact.id} Waha::Client::Timeout")
  end
end
