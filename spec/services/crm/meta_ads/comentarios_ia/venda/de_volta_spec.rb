require 'rails_helper'

# #4010: "Colocar de volta" no Direct.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::DeVolta do
  include_context 'with a venda na conversa'

  let(:resposta) { Autonomia::Agents::Operate::ReplyJob }
  let(:ana) { na_porta(agente('Ana')) }
  let!(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }

  before do
    create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso', selling_since: 1.day.ago)
    ana
    evento(:replied)
  end

  def evento(tipo, conversa = conversation)
    Autonomia::Agents::AgentEvent.create!(account: account, agent: ana, conversation_id: conversa.id, event_type: tipo)
  end

  def tirar!
    Autonomia::Agents::Operate::InboxConnector.new(agent: ana, inbox: inbox).perform(connect: false)
    ana.reload
  end

  def escreve(texto = 'oi?', conversa: conversation, **outros)
    create(:message, { account: account, inbox: inbox, conversation: conversa, message_type: :incoming, content: texto }.merge(outros))
  end

  def voltar(mostrado = { acao: 'poe', nome: 'Ana' })
    described_class.new(inbox: inbox, account_user: dona).call(mostrado: mostrado)
  end

  it 'volta a mesma que respondia, mesmo com outro agente que serviria, e pede a resposta de quem esperou', :aggregate_failures do
    agente('Clara')
    tirar!

    expect { expect(voltar.agente).to eq(ana) }.to have_enqueued_job(Crm::MetaAds::ComentariosIa::Venda::ResponderQuemEsperouJob).with(inbox.id)
    expect(ana.reload).to be_operating
    expect(Autonomia::Agents::QuemResponde.porta_da_caixa(inbox).agent).to eq(ana)
  end

  it 'a que alguém parou e atende em outra caixa continua parada' do
    na_outra = create(:channel_instagram, account: account).inbox
    na_porta(ana, caixa: na_outra)
    tirar!
    ana.update!(status: :paused, enabled: false)

    expect(Crm::MetaAds::ComentariosIa::Venda::ComoEntra.new(inbox).entrada.na_tela).to eq(acao: 'cria', nome: 'Clara')
  end

  it 'mudou depois que a tela mostrou, ou sem poder mexer em agentes: nada é feito', :aggregate_failures do
    tirar!
    erro = Crm::MetaAds::ComentariosIa::Painel::Error
    expect { voltar(acao: 'poe', nome: 'Clara') }.to raise_error(erro, 'attendant_changed')

    membro = create(:user, account: account, role: :agent)
    create(:inbox_member, inbox: inbox, user: membro)
    quem = membro.account_users.find_by(account: account)
    por_ele = described_class.new(inbox: inbox, account_user: quem)
    expect { por_ele.call(mostrado: { acao: 'poe', nome: 'Ana' }) }.to raise_error(erro, 'agent_not_allowed')
    expect(Autonomia::Agents::AgentInbox.where(inbox: inbox)).to be_empty
  end

  describe 'quem ficou esperando' do
    def responder = described_class.responder_quem_esperou(inbox)

    before do
      tirar!
      voltar
    end

    it 'a última palavra é dela: volta para a atendente e é respondida', :aggregate_failures do
      pergunta = escreve

      expect { expect(responder).to eq(1) }.to have_enqueued_job(resposta).with(conversation.id, pergunta.id)
      expect(conversation.reload.ai_assignee).to eq(inbox.reload.agent_bot)
    end

    it 'a resposta que falhou no envio não chegou a ela: é respondida' do
      pergunta = escreve('Quero comprar. Como faço?')
      escreve('Oi!', message_type: :outgoing, sender: inbox.reload.agent_bot, status: :failed)

      expect { responder }.to have_enqueued_job(resposta).with(conversation.id, pergunta.id)
    end

    describe 'uma resposta por mensagem' do
      before { allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new) }

      it 'dois toques, com a Fase 2 desligada: a IA é chamada uma vez', :aggregate_failures do
        expect(Autonomia::Agents::Fase2.ligada?(account)).to be(false)
        pergunta = escreve

        expect { 2.times { voltar && responder } }.to have_enqueued_job(resposta).with(conversation.id, pergunta.id).once
        expect { escreve('alguém?') && responder }.to have_enqueued_job(resposta).once
      end

      it 'não entrou na fila: o job repetido pede de novo', :aggregate_failures do
        pergunta = escreve
        allow(resposta).to receive(:perform_later).and_raise(IOError)
        expect { responder }.to raise_error(IOError)

        allow(resposta).to receive(:perform_later).and_call_original
        expect { responder }.to have_enqueued_job(resposta).with(conversation.id, pergunta.id).once
      end

      it 'cache fora do ar: responde assim mesmo' do
        escreve
        allow(Rails.cache).to receive(:write).and_return(nil)
        expect { responder }.to have_enqueued_job(resposta).once
      end

      it 'saiu e voltou logo em seguida: responde de novo', :aggregate_failures do
        pergunta = escreve
        responder

        tirar!
        voltar
        expect { responder }.to have_enqueued_job(resposta).with(conversation.id, pergunta.id).once

        # Parada sem sair da caixa: o vínculo é o mesmo.
        ana.reload.update!(status: :paused, enabled: false)
        expect { voltar }.not_to(change { Autonomia::Agents::QuemResponde.porta_da_caixa(inbox).id })
        expect { responder }.to have_enqueued_job(resposta).with(conversation.id, pergunta.id).once
      end
    end

    it 'alguém da equipe entra na conversa na mesma hora: fica com quem entrou', :aggregate_failures do
      escreve
      entrega = Conversations::AssignmentService
      travada = nil
      allow(entrega).to receive(:new).and_wrap_original do |original, **dados|
        travada = ActiveRecord::Base.connection.open_transactions
        original.call(**dados)
      end
      antes = ActiveRecord::Base.connection.open_transactions
      responder

      expect(entrega).to have_received(:new).once
      expect(travada).to be > antes
    end

    it 'não mexe em quem já foi respondido, está com alguém, passou do prazo ou está com a equipe', :aggregate_failures do
      escreve
      casos = {
        'respondida' => -> { escreve('Oi!', message_type: :outgoing, sender: user) },
        'com alguém' => -> { conversation.update!(assignee: user) },
        'passada para a equipe' => -> { evento(:handed_off) },
        'nasceu de uma reclamação' => -> { origem!(conversation, 'private_reply' => nil) },
        'bloqueada' => -> { conversation.contact.update!(blocked: true) },
        'fora do prazo' => -> { conversation.messages.incoming.find_each { |message| message.update!(created_at: 25.hours.ago) } }
      }

      casos.each do |caso, preparar|
        ActiveRecord::Base.transaction do
          preparar.call
          conversation.reload
          expect(responder).to eq(0), caso
          raise ActiveRecord::Rollback
        end
        conversation.reload
      end
    end
  end
end
