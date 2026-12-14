require 'rails_helper'

# #3330 — conserto dos contatos que já nasceram com o código interno do WhatsApp no nome.
describe Waha::NomesAntigos do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:inbox) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1' }).inbox }
  let(:client) { instance_double(Waha::Client) }
  let!(:antigo) { contato('5511900000001') }

  def contato(digitos, conta: account, caixa: inbox, **)
    codigo = "#{digitos}@c.us"
    criado = create(:contact, account: conta, name: codigo, phone_number: "+#{digitos}",
                              additional_attributes: { 'city' => 'Campinas' },
                              custom_attributes: { 'waha_whatsapp_chat_id' => codigo, 'waha_whatsapp_jid' => codigo }, **)
    create(:contact_inbox, contact: criado, inbox: caixa) if caixa
    criado
  end

  def nomes(**)
    described_class.new(account: account, pausa: 0, **)
  end

  def relatorio(linhas)
    linhas.map(&:to_a)
  end

  before do
    allow(Waha::Client).to receive(:new).and_return(client)
    allow(client).to receive(:contact).and_return({ 'name' => '', 'pushname' => 'Mari' })
  end

  it 'a prévia diz de onde viria o nome e não grava nada' do
    linhas = nil
    expect { linhas = nomes.corrigir }.not_to(change { antigo.reload.attributes })

    expect(relatorio(linhas)).to eq([[antigo.id, :trocar, :perfil]])
  end

  it 'troca o nome e guarda o anterior sem perder os outros atributos' do
    expect(relatorio(nomes(gravar: true).corrigir)).to eq([[antigo.id, :trocado, :perfil]])

    antigo.reload
    expect(antigo.name).to eq('Mari')
    expect(antigo.additional_attributes).to include('city' => 'Campinas',
                                                    'waha_nome_anterior' => include('nome' => '5511900000001@c.us', 'novo' => 'Mari'))
    expect(nomes.pendentes).to be_empty
  end

  it 'sem nome no WhatsApp, fica o telefone formatado' do
    allow(client).to receive(:contact).and_return({ 'name' => '5511900000001@c.us' })

    nomes(gravar: true).corrigir

    expect(antigo.reload.name).to eq('+55 11 90000-0001')
  end

  it 'só entra nome igual ao código do próprio contato, desta conta, e nunca grupo' do
    contato('5511900000002').update!(name: 'Maria 5511900000002@c.us')
    contato('5511900000003').update!(name: '5511900000009@c.us')
    contato('5511900000004', conta: create(:account), caixa: nil)
    create(:contact, account: account, name: '1203@g.us', custom_attributes: { 'waha_whatsapp_chat_id' => '1203@g.us' })
    so_lid = create(:contact, account: account, name: '777@lid', custom_attributes: { 'waha_whatsapp_lid' => '777@lid' })

    expect(nomes.pendentes).to contain_exactly(antigo, so_lid)
  end

  it 'relata cada contato assim que termina, mesmo que a rodada caia depois' do
    contato('5511900000002')
    respostas = [{ 'pushname' => 'Mari' }]
    allow(client).to receive(:contact) { respostas.shift || raise(Errno::ECONNRESET) }
    vistas = []

    expect { nomes(gravar: true).corrigir { |linha| vistas << linha } }.to raise_error(Errno::ECONNRESET)

    expect(relatorio(vistas)).to eq([[antigo.id, :trocado, :perfil]])
  end

  it 'contato só com o código @lid é perguntado por ele' do
    antigo.destroy!
    so_lid = create(:contact, account: account, name: '777@lid', custom_attributes: { 'waha_whatsapp_lid' => '777@lid' })
    create(:contact_inbox, contact: so_lid, inbox: inbox)

    expect(relatorio(nomes(gravar: true).corrigir)).to eq([[so_lid.id, :trocado, :perfil]])
    expect(client).to have_received(:contact).with(hash_including(chat_id: '777@lid'))
  end

  it 'contato sem caixa WAHA recebe o telefone, sem perguntar ao motor' do
    antigo.contact_inboxes.destroy_all

    expect(relatorio(nomes(gravar: true).corrigir)).to eq([[antigo.id, :trocado, :telefone]])
    expect(client).not_to have_received(:contact)
  end

  it 'respeita o lote e continua no seguinte' do
    outro = contato('5511900000002')

    expect(nomes(gravar: true, lote: 1).corrigir.map(&:contact_id)).to eq([antigo.id])
    expect(nomes(gravar: true, lote: 1).corrigir.map(&:contact_id)).to eq([outro.id])
  end

  it 'sessão que falha seguidas vezes sai da rodada e não gasta o lote; as outras seguem' do
    3.times { |i| contato("551190000001#{i}") }
    outra = create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's2' }).inbox
    da_outra = contato('5511900000020', caixa: outra)
    allow(client).to receive(:contact).with(hash_including(session: 's1')).and_raise(Waha::Client::Timeout, 'sem resposta')

    linhas = nomes(gravar: true, lote: 1).corrigir

    expect(linhas.map(&:motivo)).to eq(%i[motor_sem_resposta motor_sem_resposta motor_sem_resposta sessao_fora perfil])
    expect(linhas.last.contact_id).to eq(da_outra.id)
    expect(antigo.reload.name).to eq('5511900000001@c.us')
  end

  it 'nome escrito por pessoa no meio da rodada não é trocado' do
    allow(client).to receive(:contact) do
      Contact.find(antigo.id).update!(name: 'Dona Maria')
      { 'pushname' => 'Mari' }
    end

    expect(relatorio(nomes(gravar: true).corrigir)).to eq([[antigo.id, :mantido, :nome_mudou]])
    expect(antigo.reload.name).to eq('Dona Maria')
  end

  it 'contato com outro campo inválido é pulado sem parar os outros' do
    antigo.update_columns(email: 'nao-e-email') # rubocop:disable Rails/SkipsModelValidations
    outro = contato('5511900000002')

    expect(relatorio(nomes(gravar: true).corrigir)).to eq(
      [[antigo.id, :pulado, 'ActiveRecord::RecordInvalid'], [outro.id, :trocado, :perfil]]
    )
  end

  describe '#desfazer' do
    before { nomes(gravar: true).corrigir }

    it 'a prévia não grava; gravando, devolve o nome anterior e tira o registro' do
      expect(relatorio(nomes.desfazer)).to eq([[antigo.id, :devolver, :nome_anterior]])
      expect(antigo.reload.name).to eq('Mari')

      expect(relatorio(nomes(gravar: true).desfazer)).to eq([[antigo.id, :devolvido, :nome_anterior]])
      expect(antigo.reload.name).to eq('5511900000001@c.us')
      expect(antigo.additional_attributes).to eq({ 'city' => 'Campinas' })
    end

    it 'nome mudado depois por uma pessoa fica como está' do
      antigo.reload.update!(name: 'Dona Maria')

      expect(relatorio(nomes(gravar: true).desfazer)).to eq([[antigo.id, :mantido, :nome_mudou]])
      expect(antigo.reload.name).to eq('Dona Maria')
    end
  end
end
