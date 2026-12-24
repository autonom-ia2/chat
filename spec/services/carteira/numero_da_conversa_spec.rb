require 'rails_helper'

# #4147 — no WhatsApp por QR Code, o seguro só sai para o número que vai receber a resposta. Os dados são fictícios.
RSpec.describe Carteira::NumeroDaConversa, :aggregate_failures do
  let(:consulta) { Autonomia::Agents::Tools::Native::SegurosDoCliente }
  let(:account) { com_a_carteira!(conta_da_fase2).tap { |conta| conta.enable_features!(consulta::FLAG) } }
  let(:agent) { ligar_o_seguro_no!(criar_principal(account)) }
  let(:inbox) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 'corretora' }).inbox }
  let(:contato) { create(:contact, account: account, phone_number: '+5511900000031') }
  let(:conversa) do
    create(:conversation, account: account, inbox: inbox, contact: contato, contact_inbox: create(:contact_inbox, contact: contato, inbox: inbox))
  end
  let(:cpf) { '10020030088' }
  let(:motor) { instance_double(Waha::Client) }
  let!(:apolice) do
    create(:carteira_apolice, account: account, dono_documento: cpf, numero: 'EX-000111', numero_chave: 'EX000111', placa: 'ABC1D23')
  end

  before { allow(ConversaCanal::ClienteDoMotor).to receive(:para).and_return(motor) }

  def endereco!(**atributos)
    contato.update!(custom_attributes: atributos.transform_keys { |chave| "waha_whatsapp_#{chave}" })
  end

  def consultar(ligacao: nil, **params)
    delivery = Autonomia::Agents::Tools::Delivery.new(conversation: conversa.reload, agent_inbox: nil, origin_message_id: 1)
    delivery.na_ligacao!(ligacao, ouvido: Autonomia::Agents::Voz::OuvidoNaLigacao.new(ligacao)) if ligacao
    JSON.parse(consulta.new(agent: agent, params: params.stringify_keys, delivery: delivery).call)
  end

  def disse(texto)
    create(:message, account: account, inbox: inbox, conversation: conversa, message_type: :incoming, content: texto)
  end

  describe 'quem escreve do número da ficha' do
    before { apolice.update!(contact: contato) }

    it 'tem a resposta sem dizer nada, com ou sem o nono dígito' do
      contato.update!(phone_number: '+5511987654321')
      ['5511987654321@c.us', '551187654321@c.us'].each do |endereco|
        endereco!(chat_id: endereco)
        expect(consulta.no_turno?(conversa.reload)).to be(true)
        expect(consultar['seguros'].pluck('numero_da_apolice')).to eq(['EX-000111'])
      end
    end

    it 'com o número escondido pelo WhatsApp, o motor diz qual é' do
      endereco!(chat_id: '123456789@lid')
      allow(motor).to receive(:phone_of_lid).and_return({ 'pn' => '5511900000031@c.us' }, { 'pn' => nil })

      expect(consultar['situacao']).to eq('seguros')
      expect(consultar['situacao']).to eq('precisa_confirmar')
    end

    it 'a resposta que iria para outro número não leva o seguro da ficha' do
      endereco!(chat_id: '5511900000099@c.us', jid: '5511900000031@c.us')
      expect(consultar['situacao']).to eq('precisa_confirmar')
    end
  end

  it 'sem saber para onde a resposta vai, no grupo e na ficha de dois números, a consulta não aparece' do
    [{}, { chat_id: '120363000000@g.us' }].each do |atributos|
      endereco!(**atributos)
      expect(consulta.no_turno?(conversa.reload)).to be(false)
      expect(consultar['situacao']).to eq('outro_canal')
    end

    endereco!(chat_id: '5511900000031@c.us')
    expect(consulta.no_turno?(conversa.reload)).to be(true)
    create(:contact_inbox, contact: contato, inbox: inbox)
    expect(consulta.no_turno?(conversa.reload)).to be(false)
  end

  it 'a consulta guarda para onde a resposta vai, e a troca depois dela é vista, sem perguntar nada ao WhatsApp' do
    destino = Autonomia::Agents::Operate::DestinoDoSeguro
    endereco!(chat_id: '5511900000031@c.us')
    delivery = Autonomia::Agents::Tools::Delivery.new(conversation: conversa.reload, agent_inbox: nil, origin_message_id: 1)
    expect(delivery.destino_do_seguro).to be_nil

    consulta.new(agent: agent, params: {}, delivery: delivery).call
    expect(destino.mudou?(conversa.reload, delivery.destino_do_seguro)).to be(false)

    endereco!(chat_id: '123456789@lid')
    expect(destino.mudou?(conversa.reload, delivery.destino_do_seguro)).to be(true)
  end

  it 'a confirmação vale só para o número que confirmou' do
    endereco!(chat_id: '5511900000031@c.us')
    disse("Meu CPF é #{cpf}")
    expect(consultar(cpf: cpf, placa: 'ABC1D23')['situacao']).to eq('seguros')
    expect(consultar['situacao']).to eq('seguros')

    endereco!(chat_id: '5511900000099@c.us')
    expect(consultar['situacao']).to eq('precisa_confirmar')
    expect(Carteira::Confirmacao.sole.as_json.keys).not_to include('documento', 'numero')
  end

  describe 'o CPF que o número de antes da troca disse' do
    before { endereco!(chat_id: '5511900000031@c.us', jid: '5511900000031@c.us', lid: '123@lid') }

    def reconhece?
      [consultar(placa: 'ABC1D23'), consultar(cpf: cpf, placa: 'ABC1D23')].any? { |resposta| resposta.key?('seguros') }
    end

    it 'não serve para o novo, no mesmo dia e sem ninguém ter sido reconhecido' do
      disse("Meu CPF é #{cpf}")
      endereco!(chat_id: '5511900000099@c.us')
      expect(reconhece?).to be(false)

      disse("Meu CPF é #{cpf}")
      expect(consultar(placa: 'ABC1D23')['situacao']).to eq('seguros')
    end

    it 'não serve quando a corretora troca o telefone e o conector grava o endereço depois' do
      disse("Meu CPF é #{cpf}")
      contato.update!(phone_number: '+5511900000099', custom_attributes: Waha::TelefoneNovo.custom_attributes(contato, '+5511900000099'))
      Waha::ContactChatId.store!(contato, '5511900000099@c.us')
      expect(reconhece?).to be(false)
    end

    it 'não serve quando a ficha é juntada a outra, com outro WhatsApp' do
      disse("Meu CPF é #{cpf}")
      fica = create(:contact, account: account, custom_attributes: { 'waha_whatsapp_chat_id' => '5511900000099@c.us' })
      ContactMergeAction.new(account: account, base_contact: fica, mergee_contact: contato).perform
      expect(consulta.no_turno?(conversa.reload)).to be(true)
      expect(reconhece?).to be(false)
    end

    it 'não serve quando a planilha troca o endereço' do
      disse("Meu CPF é #{cpf}")
      DataImports::Csv::ContactWriter.new(account).perform('phone_number' => '+5511900000031', 'waha_whatsapp_chat_id' => '5511900000099@c.us')
      expect(reconhece?).to be(false)
    end

    it 'não volta a servir quando quem leu a ficha antes da troca grava depois dela' do
      disse("Meu CPF é #{cpf}")
      lida_antes = Contact.find(contato.id)
      contato.update!(additional_attributes: { 'telefones_declarados' => { '+5511900000077' => true } })
      endereco!(chat_id: '5511900000099@c.us')
      lida_antes.update!(additional_attributes: { 'description' => 'Prefere falar à tarde' })
      expect(reconhece?).to be(false)
      expect(contato.reload.additional_attributes).to include('description', 'telefones_declarados')
    end

    it 'não serve o de dias atrás quando a troca foi antes de ela ficar marcada' do
      disse("Meu CPF é #{cpf}")
      travel_to(2.days.from_now) { expect(reconhece?).to be(false) }
    end

    it 'é o mesmo WhatsApp que passou a mandar pelo código: continua valendo' do
      disse("Meu CPF é #{cpf}")
      allow(motor).to receive(:phone_of_lid).and_return({ 'pn' => '5511900000031@c.us' })
      Waha::ContactChatId.store!(contato, '123@lid')
      expect(consultar(placa: 'ABC1D23')['situacao']).to eq('seguros')
    end
  end

  describe 'na ligação' do
    let(:call) { create(:call, conversation: conversa, provider: :waha, status: 'in_progress') }

    before do
      apolice.update!(contact: contato)
      endereco!(chat_id: '5511900000031@c.us')
    end

    def ligou_de(endereco)
      allow(motor).to receive(:c2y_calls).and_return([{ 'id' => call.provider_call_id, 'from' => endereco }])
    end

    it 'quem liga do número da conversa ouve o seguro dele' do
      ligou_de('5511900000031@c.us')
      expect(consultar(ligacao: call)['situacao']).to eq('seguros')
    end

    it 'quem liga de outro número, ou de um que o motor não diz qual é, não ouve' do
      ligou_de('5511900000099@c.us')
      expect(consultar(ligacao: call)['situacao']).to eq('outro_canal')

      allow(motor).to receive(:c2y_calls).and_return([])
      expect(consultar(ligacao: call)['situacao']).to eq('outro_canal')

      allow(motor).to receive(:c2y_calls).and_raise(Waha::Client::Timeout.new('demorou'))
      expect(consultar(ligacao: call)['situacao']).to eq('outro_canal')
    end
  end

  it 'no WhatsApp oficial vale o número do vínculo, e nada é perguntado ao motor' do
    canal = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    vinculo = create(:contact_inbox, contact: contato, inbox: canal.inbox, source_id: '5511900000031')
    oficial = create(:conversation, account: account, inbox: canal.inbox, contact: contato, contact_inbox: vinculo)

    expect(described_class.da(oficial)).to have_attributes(telefone: '5511900000031', chave: nil)
    de_outro_sistema = create(:conversation, account: account, inbox: create(:channel_api, account: account).inbox)
    expect(described_class.conhecido?(de_outro_sistema)).to be(false)
  end
end
