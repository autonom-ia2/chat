require 'rails_helper'

# #4147 — a equipe diz quem é o cliente no Instagram, no Messenger, no site e no e-mail, e o agente responde ali. O que ela diz vale para
# a pessoa daquela conversa. Os dados são fictícios.
RSpec.describe 'O seguro com a equipe, nos canais sem número', :aggregate_failures, type: :request do
  let(:equipe) { Carteira::ComAEquipe }
  let(:account) do
    com_a_carteira!(conta_da_fase2).tap do |conta|
      conta.enable_features!(Autonomia::Agents::Tools::Native::SegurosDoCliente::FLAG)
      Carteira::Leitor::Liberado.ligar!(conta)
    end
  end
  let(:ana) { create(:user, account: account, role: :agent, name: 'Ana Exemplo') }
  let(:agent) { ligar_o_seguro_no!(criar_principal(account)) }
  let(:vinculo) do
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: caixa, account: account, agent_bot: create(:agent_bot, account: account))
  end
  let(:marcela) { create(:contact, account: account, name: 'Marcela Exemplo', email: 'marcela@exemplo.com') }
  let(:conversa) { nova_conversa }
  let!(:pergunta) do
    create(:message, account: account, conversation: conversa, inbox: caixa, message_type: :incoming, content: 'Meu seguro vence quando?')
  end
  let(:cpf) { '10020030088' }
  let(:base) { "/api/v1/accounts/#{account.id}/conversations/#{conversa.display_id}/seguro_com_a_equipe" }
  let!(:do_marido) { criar_apolice(create(:contact, account: account, name: 'João Exemplo'), dono_documento: cpf) }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_AGENT_MEDIA: 'false', AI_HUMANIZE_DELIVERY: 'false') { example.run }
  end

  before do
    create(:inbox_member, inbox: caixa, user: ana)
    conversa.update!(ai_assignee: vinculo.agent_bot)
    resposta = Autonomia::Agents::AnswerResult.new(reply: 'Vale até março.', confidence: 0.9, handoff: { should: false, reason: nil },
                                                   used_knowledge: [], answered_from_knowledge: false)
    allow(Autonomia::Agents::Answerer).to receive(:new).and_return(instance_double(Autonomia::Agents::Answerer, answer: resposta))
    consultar
    conversa.reload.update!(assignee: ana, ai_assignee: nil)
  end

  def nova_conversa(do_vinculo = create(:contact_inbox, contact: marcela, inbox: caixa))
    create(:conversation, account: account, inbox: caixa, contact: marcela, assignee: nil, contact_inbox: do_vinculo)
  end

  def consultar(nela = conversa)
    delivery = Autonomia::Agents::Tools::Delivery.new(conversation: nela.reload, agent_inbox: vinculo, origin_message_id: pergunta.id)
    JSON.parse(Autonomia::Agents::Tools::Native::SegurosDoCliente.new(agent: agent, params: {}, delivery: delivery).call)['situacao']
  end

  def faixa
    get base, headers: ana.create_new_auth_token
    response.parsed_body['seguroComAEquipe']
  end

  def escolher_o_cliente!
    post base, params: { acao: 'cliente', evento: faixa['evento'], cliente: "pessoa:#{do_marido.contact_id}" },
               headers: ana.create_new_auth_token, as: :json
  end

  def o_agente_volta! = Carteira::ComAEquipeJob.new.perform(equipe.ultimo(conversa).id)

  def falas = conversa.messages.reload.where(sender_type: 'AgentBot', private: false).pluck(:content)

  def reconhecidos(nela = conversa) = equipe::Reconhecido.new(nela.reload).seguros

  shared_examples 'a equipe resolve e o agente responde' do
    it 'escolhido o cliente, o agente responde ali, e a faixa não fala de modelo' do
      expect(faixa).to include('motivo' => 'QUEM', 'porModelo' => false)
      escolher_o_cliente!
      # O WhatsApp da ficha não tem nada com esta conversa.
      travel 1.second
      Contact.find(marcela.id).update!(additional_attributes: { Carteira::NumeroDaConversa::TROCOU_EM => Time.current.to_f })
      o_agente_volta!

      expect(falas).to eq(['Vale até março.'])
      expect(Carteira::Confirmacao.find_by!(contact_inbox: conversa.contact_inbox))
        .to have_attributes(documento: cpf, numero: Carteira::PessoaDoCanal.da(conversa.reload).chave)
      expect(reconhecidos).to contain_exactly(do_marido)
    end
  end

  shared_examples 'canal da Meta' do
    it_behaves_like 'a equipe resolve e o agente responde'

    it 'a ficha ganha outra conta desta caixa depois do toque: nada é gravado, e a conversa fica com a equipe' do
      escolher_o_cliente!
      create(:contact_inbox, contact: marcela, inbox: caixa)
      o_agente_volta!

      expect(Carteira::Confirmacao.where(documento: cpf)).to be_empty
      expect(falas).to be_empty
      expect(conversa.reload.assignee).to eq(ana)
    end

    it 'passado o prazo, a faixa sabe que não há modelo' do
      travel 25.hours
      expect(faixa).to include('foraDoPrazo' => true, 'porModelo' => false)
    end
  end

  context 'with Instagram' do
    let(:caixa) { create(:channel_instagram, account: account).inbox }

    it_behaves_like 'canal da Meta'
  end

  context 'with Messenger' do
    let(:caixa) { create(:inbox, account: account, channel: create(:channel_instagram_fb_page, account: account)) }

    it_behaves_like 'canal da Meta'
  end

  context 'with o chat do site' do
    let(:caixa) { create(:channel_widget, account: account).inbox }

    it_behaves_like 'a equipe resolve e o agente responde'

    it 'vale só para aquela conversa, por um dia' do
      escolher_o_cliente!
      o_agente_volta!
      outra = nova_conversa(conversa.contact_inbox)
      expect(reconhecidos(outra)).to be_empty
      expect(consultar(outra)).to eq('precisa_confirmar')

      travel(Carteira::PessoaDoCanal::NO_SITE + 1.minute)
      expect(reconhecidos).to be_empty
      expect(consultar).to eq('precisa_confirmar')
    end
  end

  context 'with e-mail' do
    let(:caixa) { create(:channel_email, account: account).inbox }

    it_behaves_like 'a equipe resolve e o agente responde'

    it 'a ficha passa para outro e-mail depois do toque: nada é gravado para ele, e o agente não fala' do
      escolher_o_cliente!
      travel 1.second
      Contact.find(marcela.id).update!(email: 'outra@exemplo.com')
      o_agente_volta!

      expect(Carteira::Confirmacao.where(documento: cpf)).to be_empty
      expect(falas).to be_empty
      expect(conversa.reload.assignee).to eq(ana)
    end
  end
end
