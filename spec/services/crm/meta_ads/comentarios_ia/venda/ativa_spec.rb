require 'rails_helper'

# #4010: a régua única da venda na conversa.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::Ativa do
  include_context 'with a venda na conversa'

  let!(:care) { create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Mentoria por R$ 497', selling_since: 1.day.ago) }
  let!(:atendente) { na_porta(agente('Ana')) }
  let(:conversation) { do_post(care) }

  describe '.na_conversa' do
    it 'devolve o cuidado do post de onde a pessoa veio' do
      expect(described_class.na_conversa(conversation)).to eq(care)
    end

    {
      'chave da conta desligada' => -> { account.disable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG) },
      'cuidado pausado' => -> { care.update!(status: 'paused') },
      'parou de vender' => -> { care.update!(selling_since: nil) },
      'cuidado apagado' => -> { care.destroy! },
      'só a chave de IA da instalação' => -> { Integrations::Hook.where(account: account).delete_all },
      'atendente parada' => -> { atendente.update!(status: :paused, enabled: false) },
      'Agentes desligados' => -> { allow(Autonomia::Agents::Config).to receive(:enabled?).with(account).and_return(false) },
      'conversa de reclamação' => -> { origem!(conversation, 'private_reply' => nil) },
      'conversa sem post' => -> { conversation.update!(additional_attributes: {}) },
      'cuidado de outra caixa' => -> { care.update!(inbox: create(:channel_instagram, account: account).inbox) }
    }.each do |caso, mudar|
      it "nil com #{caso}" do
        conversation
        instance_exec(&mudar)

        expect(described_class.na_conversa(conversation.reload)).to be_nil
      end
    end

    it 'com a chave desligada, não consulta o banco' do
      account.disable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG)
      carregada = Conversation.includes(:account).find(conversation.id)

      expect(consultas { described_class.na_conversa(carregada) }).to eq(0)
    end

    it 'sem conseguir ler, o turno segue sem a venda, e o erro vai ao rastreador' do
      allow(described_class).to receive(:vendendo).and_raise(ActiveRecord::StatementInvalid)
      rastreador = instance_double(ChatwootExceptionTracker, capture_exception: nil)
      allow(ChatwootExceptionTracker).to receive(:new).and_return(rastreador)

      expect(described_class.na_conversa(conversation)).to be_nil
      expect(rastreador).to have_received(:capture_exception)
    end
  end

  describe '.pode_oferecer_a_venda?' do
    def pode?(caixa: inbox, quem: dona)
      described_class.pode_oferecer_a_venda?(inbox: caixa, account_user: quem)
    end

    it 'sim para quem muda o Direct; não sem a caixa do Instagram ou com a chave desligada', :aggregate_failures do
      expect(pode?).to be(true)
      expect(pode?(caixa: nil)).to be(false)
      expect(pode?(caixa: create(:inbox, account: account))).to be(false)
      account.disable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG)
      expect(pode?(caixa: inbox.reload)).to be(false)
    end

    it 'quem não pode mexer em agentes só vê a venda quando já há atendente', :aggregate_failures do
      pessoa = create(:user, account: account, role: :agent)
      vinculo = pessoa.account_users.find_by(account: account)
      expect(pode?(quem: vinculo)).to be(false)

      create(:inbox_member, inbox: inbox, user: pessoa)
      expect(pode?(quem: vinculo.reload)).to be(true)

      atendente.update!(status: :paused, enabled: false)
      expect(pode?(quem: vinculo)).to be(false)
    end

    it 'com robô de outro sistema no Direct, a venda não aparece' do
      outra = create(:channel_instagram, account: account).inbox
      AgentBotInbox.create!(inbox: outra, account: account, agent_bot: create(:agent_bot, account: account, outgoing_url: 'https://robo.example'))

      expect(pode?(caixa: outra)).to be(false)
    end
  end

  describe '.sem_nada_a_dizer?' do
    let(:venda) { Crm::MetaAds::ComentariosIa::Venda }
    let(:instrucao) { 'Receba quem escreve no Direct.' }

    before { atendente.update!(instruction: instrucao, config: { venda::MARCA => venda.impressao(instrucao) }) }

    def sem_nada?
      described_class.sem_nada_a_dizer?(atendente.reload, inbox.reload)
    end

    it 'não, enquanto um post vende nesta caixa; sim quando nenhum mais vende' do
      expect(sem_nada?).to be(false)
      care.update!(status: 'paused')
      expect(sem_nada?).to be(true)
      create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso', selling_since: 1.hour.ago)
      expect(sem_nada?).to be(false)
    end

    it 'sim com a chave da conta desligada: ninguém fica falando sozinho' do
      account.disable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG)

      expect(sem_nada?).to be(true)
    end

    it 'não para a atendente que ganhou instrução ou material, nem para o agente que já era da conta', :aggregate_failures do
      care.update!(selling_since: nil)
      expect(sem_nada?).to be(true)

      material = Autonomia::Agents::Source.new(agent: atendente, account: account, kind: 'knowledge', source_type: 'txt', reference: 'a.txt')
      material.save!(validate: false)
      Autonomia::Agents::Source.where(id: material.id).update_all(review_status: 'accepted') # rubocop:disable Rails/SkipsModelValidations
      expect(sem_nada?).to be(false)
      material.delete

      atendente.update!(instruction: 'Fale das nossas mentorias.')
      expect(sem_nada?).to be(false)

      atendente.update!(instruction: instrucao, config: {})
      expect(sem_nada?).to be(false)
    end
  end

  # "Já chamei a equipe" lido pela IA do CRM não tira a conversa no meio da venda.
  describe '.segura?' do
    let(:cuidado) { create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso', selling_since: 1.day.ago) }
    let(:conversa) { do_post(cuidado).tap { |criada| criada.update!(assignee: nil) } }
    let(:ana) { na_porta(agente('Ana')) }

    before do
      ana
      Crm::MetaAdsCommentSale.create!(account: account, care: cuidado, conversation: conversa, wants_at: 1.hour.ago)
    end

    def avisou!(quando)
      Autonomia::Agents::AgentEvent.create!(account: account, agent: ana, conversation_id: conversa.id,
                                            event_type: :avisou_que_chama_alguem, created_at: quando)
    end

    it 'segura quem quer comprar, também com um aviso antigo; o aviso mais novo passa', :aggregate_failures do
      expect(described_class.segura?(conversa)).to be(true)
      avisou!(2.hours.ago)
      expect(described_class.segura?(conversa)).to be(true)
      avisou!(1.minute.ago)
      expect(described_class.segura?(conversa)).to be(false)
    end

    it 'o interesse de ontem não segura mais' do
      Crm::MetaAdsCommentSale.sole.update!(wants_at: 25.hours.ago)

      expect(described_class.segura?(conversa)).to be(false)
    end

    it 'a atendente já passou a conversa, ou parou de vender: não segura', :aggregate_failures do
      conversa.update!(additional_attributes: conversa.additional_attributes.merge('bot_handoff_waiting_since' => Time.current.iso8601))
      expect(described_class.segura?(conversa)).to be(false)
      conversa.update!(additional_attributes: conversa.additional_attributes.except('bot_handoff_waiting_since'))
      cuidado.update!(selling_since: nil)
      expect(described_class.segura?(conversa)).to be(false)
    end
  end
end
