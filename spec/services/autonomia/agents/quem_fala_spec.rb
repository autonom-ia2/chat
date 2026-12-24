require 'rails_helper'

# #4009: a regra de conduta com quem é próximo do dono ou já é cliente.
RSpec.describe Autonomia::Agents::QuemFala do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account) }

  before { account.enable_features!('contato_relacao', 'agente_sabe_quem_fala') }

  def quem(agent: nil)
    described_class.new(contact.reload, inbox: inbox, agent: agent)
  end

  def ganho(titulo)
    pipeline, stage = create_crm_pipeline(account: account, user: create(:user, account: account), name: "Funil #{titulo}")
    account.crm_cards.create!(pipeline: pipeline, stage: stage, contact: contact, title: titulo).update!(status: :won)
  end

  it 'desconhecido, contato nenhum ou flag desligada: sem regra', :aggregate_failures do
    expect(quem).to have_attributes(proxima?: false, regra: nil, regra_no_comentario: nil, marcou: nil)
    expect(described_class.new(nil, inbox: inbox)).to have_attributes(proxima?: false, regra: nil, regra_no_comentario: nil, marcou: nil)

    contact.update!(relacao: :proxima, contact_type: :customer)
    account.disable_features!('agente_sabe_quem_fala')
    expect(described_class.new(Contact.find(contact.id), inbox: inbox)).to have_attributes(proxima?: false, regra: nil, regra_no_comentario: nil)
  end

  it 'pessoa próxima vence cliente', :aggregate_failures do
    contact.update!(relacao: :proxima, contact_type: :customer)

    expect(quem).to have_attributes(proxima?: true, regra: described_class::PROXIMA, regra_no_comentario: described_class::PROXIMA_NO_COMENTARIO)
  end

  it 'cliente: diz desde quando e o que comprou, como dado', :aggregate_failures do
    contact.update!(contact_type: :customer, customer_since: Time.zone.local(2026, 3, 5))
    ganho('Jaqueta "azul"')

    expect(quem.regra).to include('já é cliente desde 03/2026', '["Jaqueta \"azul\""]', 'a não ser que ela peça')
    expect(quem.regra_no_comentario).to eq(described_class::CLIENTE_NO_COMENTARIO)
    expect(quem.regra_no_comentario).not_to include('Jaqueta')
  end

  it 'na cotação da Lia, a regra do cliente não entra; a de pessoa próxima, sim' do
    lia = Autonomia::Agents::Agent.new(account: account, agent_type: 'insurance_quote')
    contact.update!(contact_type: :customer)
    expect(quem(agent: lia).regra).to be_nil

    contact.update!(relacao: :proxima)
    expect(quem(agent: lia).regra).to eq(described_class::PROXIMA)
  end

  it 'com a pergunta ao dono em aberto, atende sem oferecer' do
    allow(Crm::Relacao::Pergunta).to receive(:new).and_return(instance_double(Crm::Relacao::Pergunta, em_aberto?: true))

    expect(quem.regra).to eq(described_class::SEM_OFERTA)
  end

  it 'com a flag desligada, o comentário nem procura o contato', :aggregate_failures do
    account.disable_features!('agente_sabe_quem_fala')
    allow(Contacts::Ficha).to receive(:contato_da_caixa).and_call_original

    quem = described_class.no_comentario(Crm::MetaAds::ComentariosIa::Comentario.new(from_id: '178900'), inbox)

    expect(quem).to have_attributes(proxima?: false, regra_no_comentario: nil)
    expect(Contacts::Ficha).not_to have_received(:contato_da_caixa)
  end

  it 'na lista de comentários, diz quais são de quem é próximo, pela mesma régua', :aggregate_failures do
    contact.update!(relacao: :proxima)
    create(:contact_inbox, contact: contact, inbox: inbox, source_id: '178900')
    create(:contact_inbox, contact: create(:contact, account: account), inbox: inbox, source_id: '178901')
    outra = create(:inbox, account: account)
    linhas = [[1, inbox.id, '178900'], [2, inbox.id, '178901'], [3, outra.id, '178900'], [4, inbox.id, nil], [5, inbox.id, '178900']]
             .map { |id, caixa, de| { id: id, inbox_id: caixa, from_id: de } }

    expect(described_class.comentarios_de_proximas(account, linhas)).to eq(Set['1', '5'])
    account.disable_features!('agente_sabe_quem_fala')
    expect(described_class.comentarios_de_proximas(account, linhas)).to be_empty
  end

  it 'no comentário, acha a pessoa pelo id na caixa, e só nela' do
    contact.update!(relacao: :proxima)
    create(:contact_inbox, contact: contact, inbox: inbox, source_id: '178900')
    comentario = Crm::MetaAds::ComentariosIa::Comentario.new(from_id: '178900')

    expect(described_class.no_comentario(comentario, inbox)).to be_proxima
    expect(described_class.no_comentario(comentario, create(:inbox, account: account))).not_to be_proxima
  end

  # #4010: quem recebeu um aviso nosso é da equipe.
  describe 'quem recebeu um aviso no WhatsApp nas últimas 24 horas' do
    let(:conversation) { conversa_pelo_celular(account, '5511987654321', contact: contact) }
    let(:inbox) { conversation.inbox }

    before do
      Crm::AvisoNoWhatsapp::Marca.gravar(account.id, '+551187654321', 'caso' => 'direct_stopped', 'inbox_id' => inbox.id)
    end

    def quem(agent: nil)
      described_class.new(contact.reload, inbox: inbox, agent: agent, conversation: conversation.reload)
    end

    it 'o agente recebe a regra, com o aviso e o link, também com as duas flags desligadas e na Lia', :aggregate_failures do
      lia = Autonomia::Agents::Agent.new(account: account, agent_type: 'insurance_quote')
      expect(quem(agent: lia).regra).to start_with(described_class::DA_EQUIPE).and include("/settings/inboxes/#{inbox.id}")

      account.disable_features!('contato_relacao', 'agente_sabe_quem_fala')
      expect(quem.regra).to start_with(described_class::DA_EQUIPE)
    end

    it 'o aviso que o agente lê não diz quem é o cliente' do
      do_cliente = create(:conversation, account: account, contact: create(:contact, account: account, name: 'Mari', phone_number: '+5511911112222'))
      create(:message, account: account, conversation: do_cliente, message_type: :incoming, content: 'quero sim!')
      Crm::AvisoNoWhatsapp::Marca.gravar(account.id, '+551187654321', 'caso' => 'wants', 'conversation_id' => do_cliente.id)

      expect(quem.regra).to include("/conversations/#{do_cliente.display_id}")
      expect(quem.regra).not_to include('Mari')
      expect(quem.regra).not_to include('quero sim')
      expect(quem.regra).not_to include('911112222')
    end

    it 'com o telefone dela só na ficha, no site ou com o número oculto, ninguém é reconhecido', :aggregate_failures do
      contact.update!(phone_number: '+5511987654321')
      do_site = create(:conversation, account: account, contact: contact)
      expect(described_class.new(contact, inbox: do_site.inbox, conversation: do_site).regra).to be_nil

      contact.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '99887766554433@lid', 'waha_whatsapp_lid' => '99887766554433@lid' })
      expect(quem.regra).to be_nil
    end

    it 'na compra, no preço e no Direct parado há alguém esperando; no resumo e no alerta dos Anúncios, não', :aggregate_failures do
      cliente = create(:conversation, account: account)
      regra = lambda do |caso|
        Crm::AvisoNoWhatsapp::Marca.gravar(account.id, '+551187654321', 'caso' => caso, 'conversation_id' => cliente.id, 'inbox_id' => inbox.id)
        quem.regra
      end
      %w[wants price direct_stopped].each do |caso|
        expect(regra.call(caso)).to include(described_class::ALGUEM_ESPERA)
        expect(regra.call(caso)).not_to include(described_class::NOS_ANUNCIOS)
      end
      %w[summary alert].each do |caso|
        expect(regra.call(caso)).to include(described_class::NOS_ANUNCIOS, '/campaigns/meta-ads')
        expect(regra.call(caso)).not_to include(described_class::ALGUEM_ESPERA)
      end
    end

    it 'o aviso sai no idioma da conta, e não no da tarefa que responde', :aggregate_failures do
      account.update!(locale: 'pt_BR')
      I18n.with_locale(:en) { expect(quem.regra).to include('"aviso":"Ninguém está respondendo o seu Direct"') }

      account.update!(locale: 'en')
      I18n.with_locale(:pt_BR) { expect(quem.regra).to include('"aviso":"Nobody is answering your Direct"') }
    end

    it 'o link do aviso só existe para quem é da equipe', :aggregate_failures do
      expect(quem.link_do_aviso).to end_with("/app/accounts/#{account.id}/settings/inboxes/#{inbox.id}")
      cliente = conversa_pelo_celular(account, '5521911112222', inbox: inbox)
      expect(described_class.new(cliente.contact, inbox: inbox, conversation: cliente).link_do_aviso).to be_nil
    end

    it 'vence pessoa próxima, que calaria o agente', :aggregate_failures do
      contact.update!(relacao: :proxima)

      expect(quem.proxima?).to be(false)
      expect(quem.regra).to start_with(described_class::DA_EQUIPE)
    end

    it 'com o Redis fora do ar, vale a regra de antes' do
      allow(Redis::Alfred).to receive(:get).and_raise(Redis::CannotConnectError)

      expect(quem.regra).to be_nil
    end
  end
end
