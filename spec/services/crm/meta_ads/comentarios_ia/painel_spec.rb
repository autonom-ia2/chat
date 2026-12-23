require 'rails_helper'

RSpec.describe Crm::MetaAds::ComentariosIa::Painel do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:alvo) { { 'kind' => 'post', 'perfil' => 'instagram-1', 'post_id' => '1790', 'networks' => ['instagram'] } }
  let(:fonte) { instance_double(Crm::MetaAds::ComentariosIa::Fonte) }
  let(:ve_tudo) { ->(_conversation) { true } }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:painel) { described_class.new(account: account, alvo: alvo, fonte: fonte, conversation_access: ve_tudo, viewer: admin) }
  let!(:care) do
    create(:crm_meta_ads_comment_care, account: account, target_kind: 'post', target_id: '1790', offer: nil, para_quem: 'Quem pedir o e-book')
  end

  def linha(id, dias: 1, momento: dias.days.ago)
    { id: id, network: 'instagram', author: "pessoa#{id}", text: "texto #{id}", momento: momento, inbox_id: inbox.id, post_id: '1790' }
  end

  def acao(comment_id, action, conversation: nil, quando: nil)
    Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: comment_id, action: action, actor: 'ai',
                                      conversation: conversation)
                             .tap { |gravada| quando && gravada.update_columns(at: quando) } # rubocop:disable Rails/SkipsModelValidations
  end

  def conversa(private_reply:, respondeu: false)
    origem = { 'care_id' => care.id, 'private_reply' => private_reply }.compact
    conversation = create(:conversation, account: account, inbox: inbox, additional_attributes: { 'meta_ads_comment' => origem })
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'oi') if respondeu
    conversation
  end

  before do
    allow(fonte).to receive(:redes).and_return({ 'instagram' => { inbox_id: inbox.id, post_id: '1790' } })
    allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1'), linha('2'), linha('3'), linha('4'), linha('5', dias: 9)],
                                               escondidas: [linha('6'), linha('7')] })
  end

  it 'diz o porquê de cada comentário que ficou com o dono e o que a IA escondeu' do
    acao('1', 'ai_seen')
    acao('1', 'to_you', conversation: conversa(private_reply: nil))
    acao('2', 'ai_seen')
    acao('2', 'private_reply_failed')
    acao('3', 'ai_seen')
    acao('6', 'ai_seen')
    acao('6', 'hide')

    payload = painel.payload

    expect(payload[:to_see].map { |item| [item[:id], item[:kind]] })
      .to eq([%w[1 complaint], %w[2 failed], %w[3 skipped], %w[4 waiting], %w[5 older]])
    expect(payload[:to_see].first[:conversation_path]).to start_with("/app/accounts/#{account.id}/conversations/")
    expect(payload[:hidden].pluck(:id)).to eq(%w[6])
    expect(payload).to include(care: 'on', care_id: care.id, para_quem: 'Quem pedir o e-book', unanswered: 4, older: 1,
                               private_available: true)
  end

  describe 'a conversa no Direct (#4059)' do
    def itens
      described_class.new(account: account, alvo: alvo, fonte: fonte, conversation_access: ve_tudo, viewer: admin).payload[:to_see]
                     .index_by { |item| item[:id] }
    end

    def mensagem(conversation, **atributos)
      create(:message, { account: account, inbox: inbox, conversation: conversation, content: 'oi' }.merge(atributos))
    end

    it 'só está aberto nas 24 h depois da última mensagem da pessoa, mesmo com a janela de 7 dias ligada' do
      allow(GlobalConfigService).to receive(:load).and_call_original
      allow(GlobalConfigService).to receive(:load).with('ENABLE_INSTAGRAM_CHANNEL_HUMAN_AGENT', nil).and_return(true)
      aberta = conversa(private_reply: nil)
      fechada = conversa(private_reply: nil)
      acao('1', 'to_you', conversation: aberta)
      acao('2', 'to_you', conversation: fechada)
      acao('3', 'to_you', conversation: conversa(private_reply: nil))
      mensagem(aberta, message_type: :incoming, created_at: 2.hours.ago)
      mensagem(fechada, message_type: :incoming, created_at: 30.hours.ago)

      expect(itens.slice('1', '2', '3', '4').transform_values { |item| item[:direct_open] })
        .to eq('1' => true, '2' => false, '3' => false, '4' => false)
    end

    it 'quem não vê a conversa não é levado ao Direct, mesmo com ele aberto' do
      aberta = conversa(private_reply: nil)
      acao('1', 'to_you', conversation: aberta)
      mensagem(aberta, message_type: :incoming, created_at: 2.hours.ago)
      sem_acesso = described_class.new(account: account, alvo: alvo, fonte: fonte, conversation_access: ->(_conversation) { false }, viewer: admin)

      expect(sem_acesso.payload[:to_see].find { |item| item[:id] == '1' }).to include(conversation_path: nil, direct_open: false)
    end

    it 'quem a equipe respondeu por lá sai da lista; a nota, a mensagem que falhou e a de antes não contam' do
      { '1' => { sender: admin }, '2' => { sender: admin, private: true }, '3' => { sender: admin, status: :failed },
        '4' => { sender: admin, created_at: 2.days.ago } }.each do |id, atributos|
        conversation = conversa(private_reply: nil)
        acao(id, 'to_you', conversation: conversation, quando: 1.hour.ago)
        mensagem(conversation, message_type: :outgoing, **atributos)
      end

      expect(itens.keys).to eq(%w[2 3 4 5])
    end

    it 'a resposta dada pelo aplicativo do Instagram também conta' do
      conversation = conversa(private_reply: nil)
      acao('1', 'to_you', conversation: conversation, quando: 1.hour.ago)
      mensagem(conversation, message_type: :outgoing, sender: nil, content_attributes: { external_echo: true })

      expect(itens).not_to have_key('1')
    end

    it 'sem saber se o privado saiu, a pessoa sai da lista quando a equipe abre a conversa depois da tentativa' do
      antes = conversa(private_reply: true)
      depois = conversa(private_reply: true)
      reclamou = conversa(private_reply: nil)
      acao('1', 'private_reply_unsure', conversation: antes, quando: 1.hour.ago)
      acao('2', 'private_reply_unsure', conversation: depois, quando: 1.hour.ago)
      acao('3', 'to_you', conversation: reclamou, quando: 1.hour.ago)
      antes.update!(agent_last_seen_at: 2.hours.ago)
      depois.update!(agent_last_seen_at: 1.minute.ago)
      reclamou.update!(agent_last_seen_at: 1.minute.ago)

      expect(itens.keys).to eq(%w[1 3 4 5])
    end
  end

  it 'diz se a IA leu o comentário antigo e quando o dono pediu para ler os de antes' do
    acao('5', 'ai_seen')
    care.update!(read_old_at: Time.zone.parse('2026-12-23T12:00:00Z'))

    payload = painel.payload

    expect(payload[:to_see].to_h { |item| [item[:id], item[:read]] }).to include('4' => false, '5' => true)
    expect(payload[:read_old_at]).to eq('2026-12-23T12:00:00Z')
  end

  # #3489: o botão "Mandar o privado do agente".
  describe 'o privado do agente (#3489)' do
    before { allow(Crm::MetaAds::ComentariosIa::MandarPrivadoJob).to receive(:perform_later) }

    it 'cada comentário com o dono diz se o botão cabe: sim onde o privado resolve, não na reclamação e no que passou de 7 dias' do
      acao('1', 'ai_seen')
      acao('1', 'to_you', conversation: conversa(private_reply: nil))
      acao('2', 'ai_seen')
      acao('2', 'private_reply_failed')
      acao('3', 'ai_seen', quando: 1.hour.ago)

      pode = painel.payload[:to_see].to_h { |item| [item[:id], item[:can_send_private]] }

      expect(pode).to eq('1' => false, '2' => true, '3' => true, '4' => true, '5' => false)
    end

    it 'a IA que leu há pouco e ainda não decidiu: sem botão, o dono espera' do
      acao('3', 'ai_seen')

      item = painel.payload[:to_see].find { |linha| linha[:id] == '3' }

      expect([item[:kind], item[:can_send_private]]).to eq(['skipped', false])
    end

    it 'o privado que já saiu e deixou o comentário na lista (Facebook): sem botão' do
      acao('3', 'ai_seen', quando: 1.hour.ago)
      acao('3', 'private_reply')

      item = painel.payload[:to_see].find { |linha| linha[:id] == '3' }

      expect([item[:kind], item[:can_send_private]]).to eq(['skipped', false])
    end

    it 'diz a hora em que o último pedido do dono acabou, para a tela saber que o job rodou' do
      acao('2', 'ai_seen', quando: 1.hour.ago)
      acao('2', 'private_reply_failed', quando: 1.hour.ago)
      tentou = acao('2', 'owner_private_tried', quando: 1.minute.ago)

      itens = painel.payload[:to_see].index_by { |linha| linha[:id] }

      expect(Time.zone.parse(itens['2'][:owner_tried_at])).to be_within(1.second).of(tentou.at)
      expect(itens['3'][:owner_tried_at]).to be_nil
    end

    it 'sem o modo privado, nenhum botão' do
      care.update!(modes: ['comment'])

      expect(painel.payload[:to_see].pluck(:can_send_private)).to all(be(false))
    end

    it 'põe o envio na fila com ids só, o anúncio só no alvo de anúncio' do
      painel.mandar_privado!('2')

      expect(Crm::MetaAds::ComentariosIa::MandarPrivadoJob).to have_received(:perform_later)
        .with(hash_including('comment_id' => '2', 'network' => 'instagram', 'post_id' => '1790', 'inbox_id' => inbox.id, 'ad_id' => nil),
              care.id)
      expect(Crm::MetaAds::ComentariosIa::MandarPrivadoJob).to have_received(:perform_later)
        .with(satisfy { |dados| dados.keys.none? { |chave| %w[text from_name].include?(chave) } }, care.id)
    end

    it 'o segundo toque no mesmo comentário (outra aba, outra pessoa) recebe in_progress e não enfileira de novo' do
      memoria = ActiveSupport::Cache::MemoryStore.new
      allow(Rails).to receive(:cache).and_return(memoria)

      painel.mandar_privado!('2')
      expect { painel.mandar_privado!('2') }.to raise_error(described_class::Error, 'in_progress')

      expect(Crm::MetaAds::ComentariosIa::MandarPrivadoJob).to have_received(:perform_later).once
    end

    it 'a fila que recusa solta a trava: o dono pode tentar de novo' do
      memoria = ActiveSupport::Cache::MemoryStore.new
      allow(Rails).to receive(:cache).and_return(memoria)
      allow(Crm::MetaAds::ComentariosIa::MandarPrivadoJob).to receive(:perform_later).and_raise(Redis::CannotConnectError)

      expect { painel.mandar_privado!('2') }.to raise_error(Redis::CannotConnectError)

      allow(Crm::MetaAds::ComentariosIa::MandarPrivadoJob).to receive(:perform_later)
      expect { painel.mandar_privado!('2') }.not_to raise_error
    end

    it 'recusa com o código que a tela explica, sem enfileirar' do
      acao('1', 'ai_seen')
      acao('1', 'to_you', conversation: conversa(private_reply: nil))

      expect { painel.mandar_privado!('1') }.to raise_error(described_class::Error, 'not_waiting')
      expect { painel.mandar_privado!('5') }.to raise_error(described_class::Error, 'too_old')
      expect { painel.mandar_privado!('999') }.to raise_error(described_class::Error, 'comment_not_found')
      expect(Crm::MetaAds::ComentariosIa::MandarPrivadoJob).not_to have_received(:perform_later)
    end

    it 'o privado já reservado ou mandado não sai outra vez (toque duplo): already_sent' do
      acao('2', 'private_reply')

      expect { painel.mandar_privado!('2') }.to raise_error(described_class::Error, 'already_sent')
    end

    it 'leitura da Meta que não ficou pronta: o código dela, sem enfileirar' do
      allow(fonte).to receive(:ler).and_return({ status: 'meta_unavailable', linhas: [], escondidas: [] })

      expect { painel.mandar_privado!('2') }.to raise_error(described_class::Error, 'meta_unavailable')
      expect(Crm::MetaAds::ComentariosIa::MandarPrivadoJob).not_to have_received(:perform_later)
    end
  end

  # #4010: o limite de mensagens por hora da Meta.
  describe 'a fila do limite por hora (#4010)' do
    let(:espera) { Crm::MetaAds::ComentariosIa::EsperaDoLimite }

    before do
      # Sem a chave da conta, a fila pula o post, como no cuidado pausado.
      account.enable_features!(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)
      Redis::Alfred.set(espera::PRONTA, 1)
      allow(Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob).to receive(:perform_later)
    end

    after { %w[1 2 3].each { |id| espera.sair!(inbox.id, id) } }

    def recusado(id)
      acao(id, 'ai_seen', quando: 1.hour.ago)
      acao(id, 'private_reply_failed', quando: 1.hour.ago)
    end

    it 'quem está na fila não está com o dono, nem com o cuidado pausado; com os 7 dias vencidos, está, com o porquê', :aggregate_failures do
      %w[1 5].each do |id|
        acao(id, 'ai_seen')
        acao(id, 'private_reply_waiting')
      end
      motivos = -> { painel.payload[:to_see].to_h { |item| [item[:id], item[:kind]] } }

      expect(motivos.call).to include('5' => 'expired')
      expect(motivos.call).not_to have_key('1')

      care.update!(status: 'paused')
      painel.cuidado.reload
      expect(motivos.call).to include('5' => 'expired')
      expect(motivos.call).not_to have_key('1')
    end

    it '"Tentar de novo" põe na fila todos os recusados que ainda não ganharam outra tentativa, e só eles', :aggregate_failures do
      lido = fonte.ler
      linhas = [linha('1', momento: 1.hour.ago), linha('2', momento: 3.hours.ago)] + lido[:linhas].drop(2)
      allow(fonte).to receive(:ler).and_return(lido.merge(linhas: linhas))
      recusado('1')
      recusado('2')
      recusado('3')
      acao('3', 'owner_private_tried')

      expect(painel.payload[:to_see].select { |item| item[:can_retry] }.pluck(:id)).to eq(%w[1 2])
      expect(painel.mandar_de_novo!).to eq(2)
      # Quem comentou primeiro (a Fonte traz o mais novo antes) é chamado primeiro.
      expect(Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob).to have_received(:perform_later).with(inbox.id, '2').once

      novo = described_class.new(account: account, alvo: alvo, fonte: fonte, conversation_access: ve_tudo, viewer: admin).payload
      expect(novo[:queue]).to include(waiting: 0, retrying: match_array(%w[1 2]), retried: 0)
      expect(novo[:to_see].pluck(:id)).not_to include('1', '2')
    end

    it 'quando o "Tentar de novo" acaba, diz quantas a Meta aceitou e quantas continuam com o dono' do
      recusado('1')
      recusado('2')
      painel.mandar_de_novo!
      %w[1 2].each do |id|
        espera.sair!(inbox.id, id)
        Crm::MetaAdsCommentAction.where(comment_id: id, action: 'private_reply_waiting').delete_all
      end
      Crm::MetaAdsCommentAction.where(comment_id: '1', action: 'private_reply_failed').delete_all
      acao('1', 'private_reply').confirm!
      linhas = fonte.ler[:linhas].reject { |linha| linha[:id].to_s == '1' }
      allow(fonte).to receive(:ler).and_return(fonte.ler.merge(linhas: linhas))

      expect(painel.payload[:queue]).to include(retrying: [], retried: 1, missed: 1)
    end

    it 'sem ninguém para tentar de novo: comment_not_found' do
      expect { painel.mandar_de_novo! }.to raise_error(described_class::Error, 'comment_not_found')
    end
  end

  # #3306: onde a IA responde e quem responde.
  describe 'a resposta no próprio comentário (#3306)' do
    def salvar(**dados)
      painel.salvar!(message: '', para_quem: '', phrases: [], status: 'on', user: admin, **dados)
    end

    it 'diz que o servidor responde no comentário, onde responde hoje, quem responde e quantas respondeu', :aggregate_failures do
      care.update!(modes: %w[comment private], public_answers_count: 4)

      payload = painel.payload

      expect(payload).to include(modes: %w[comment private], agents: [])
      expect(payload[:responders].sole).to include(network: 'instagram', caixa: inbox.name, escolhido: false)
      expect(payload[:results]).to include(public: 4)
    end

    it 'antes de ligar, nenhum modo escolhido: a tela começa com a recomendação dela' do
      care.destroy!

      expect(painel.payload).to include(modes: [])
    end

    it 'só no comentário, liga sem mensagem, sem frase e sem "para quem"' do
      salvar(quem: { modes: ['comment'], agent_id: nil })

      expect(care.reload).to have_attributes(status: 'on', modes: ['comment'], message: nil, phrases: [], agent_id: nil)
    end

    it 'com o privado, a mensagem e o "para quem" seguem obrigatórios', :aggregate_failures do
      expect { salvar(quem: { modes: %w[comment private] }) }.to raise_error(described_class::Error, 'invalid_para_quem')
      expect { salvar(para_quem: 'Quem pedir', phrases: ['Oi'], quem: { modes: ['private'] }) }
        .to raise_error(described_class::Error, 'invalid_message')
      expect { salvar(quem: { modes: ['outro'] }) }.to raise_error(described_class::Error, 'invalid_modes')
    end

    it 'sem os campos (pausar e retomar), o modo e o agente ficam como estavam' do
      care.update!(modes: ['comment'])

      salvar(status: 'paused')

      expect(care.reload).to have_attributes(status: 'paused', modes: ['comment'])
    end

    it 'o agente de outra conta é recusado' do
      de_fora = Autonomia::Agents::Agent.create!(account: create(:account), name: 'De fora', agent_type: 'custom', status: :active,
                                                 enabled: true)

      expect { salvar(quem: { modes: ['comment'], agent_id: de_fora.id }) }.to raise_error(described_class::Error, 'invalid_agent')
    end

    it 'o que a IA deixou com o dono vem como `kept`; só no privado, segue `no_private`', :aggregate_failures do
      acao('3', 'ai_seen')
      acao('3', 'kept_for_owner')
      expect(painel.payload[:to_see].find { |item| item[:id] == '3' }[:kind]).to eq('no_private')

      care.update!(modes: ['comment'])
      de_novo = described_class.new(account: account, alvo: alvo, fonte: fonte, conversation_access: ve_tudo, viewer: admin)
      expect(de_novo.payload[:to_see].find { |item| item[:id] == '3' }[:kind]).to eq('kept')
    end

    it 'pessoa próxima (#4009): o recado pessoal vem como `close_person`; o pedido da empresa que ficou com o dono, não', :aggregate_failures do
      { '2' => 'pessoal', '3' => 'empresa' }.each do |id, assunto|
        acao(id, 'ai_seen')
        acao(id, 'close_person_topic').update!(ai_decision: assunto, ai_confidence: 0.95)
        acao(id, 'kept_for_owner')
      end
      motivos = ->(vista) { vista.payload[:to_see].to_h { |item| [item[:id], item[:kind]] } }
      expect(motivos.call(painel)).to include('2' => 'close_person', '3' => 'no_private')

      care.update!(modes: ['comment'])
      de_novo = described_class.new(account: account, alvo: alvo, fonte: fonte, conversation_access: ve_tudo, viewer: admin)
      expect(motivos.call(de_novo)).to include('2' => 'close_person', '3' => 'kept')
    end
  end

  describe 'pediu o material a um cuidado que só responde no comentário (#4039)' do
    def pediu(id)
      acao(id, 'ai_seen').update!(ai_decision: 'material_request')
      acao(id, 'kept_for_owner')
    end

    def item(id)
      described_class.new(account: account, alvo: alvo, fonte: fonte, conversation_access: ve_tudo, viewer: admin)
                     .payload[:to_see].find { |linha| linha[:id] == id }
    end

    before { care.update!(modes: ['comment']) }

    it 'diz o que a pessoa pediu e leva a ligar o privado, também com o cuidado pausado', :aggregate_failures do
      pediu('3')

      expect(item('3')).to include(kind: 'material', can_send_private: false, can_turn_on_private: true)
      care.update!(status: 'paused')
      expect(item('3')).to include(kind: 'material', can_turn_on_private: true)
    end

    it 'onde ligar o privado não resolve, não oferece ligar', :aggregate_failures do
      pediu('3')
      allow(Crm::MetaAds::ComentariosIa::Rede).to receive(:privado_na_fonte?).and_return(false)

      expect(item('3')).to include(kind: 'material', can_turn_on_private: false)
    end

    it 'ligado o privado, continua com o dono, e o "Chamar no privado" vale', :aggregate_failures do
      pediu('3')
      care.update!(modes: %w[comment private])

      expect(item('3')).to include(kind: 'material_pending', can_send_private: true, can_turn_on_private: false)
    end

    it 'ligado o privado e pausado, diz que falta voltar a cuidar; sem a rede liberada, não promete isso', :aggregate_failures do
      pediu('3')
      care.update!(modes: %w[comment private], status: 'paused')

      expect(item('3')).to include(kind: 'material_paused', can_send_private: false, can_turn_on_private: false)
      allow(Crm::MetaAds::ComentariosIa::Rede).to receive(:privado_na_fonte?).and_return(false)
      expect(item('3')).to include(kind: 'material_pending', can_send_private: false)
    end

    it 'passados os 7 dias, diz que o privado não sai mais', :aggregate_failures do
      pediu('5')

      expect(item('5')).to include(kind: 'material_older', can_send_private: false, can_turn_on_private: false)
    end

    it 'o que ficou com o dono por outro motivo não oferece ligar' do
      acao('3', 'ai_seen')
      acao('3', 'kept_for_owner')

      expect(item('3')).to include(kind: 'kept', can_turn_on_private: false)
    end

    describe 'mandar para todos os que pediram' do
      let(:espera) { Crm::MetaAds::ComentariosIa::EsperaDoLimite }

      before do
        account.enable_features!(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)
        care.update!(modes: %w[comment private])
        Redis::Alfred.set(espera::PRONTA, 1)
        allow(Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob).to receive(:perform_later)
        de_quem('1' => 'ana', '2' => 'ana', '3' => 'bia', '4' => nil, '5' => 'caio')
        %w[1 2 3 4 5].each { |id| pediu(id) }
      end

      after { %w[1 2 3 4 5].each { |id| espera.sair!(inbox.id, id) } }

      # A linha '2' é o pedido mais antigo da ana; a '5' passou dos 7 dias.
      def de_quem(pessoas)
        horas = { '1' => 2, '2' => 30, '3' => 5, '4' => 6, '5' => 24 * 9 }
        linhas = pessoas.map { |id, pessoa| linha(id, momento: horas[id].hours.ago).merge(from_id: pessoa) }
        allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: linhas, escondidas: [] })
      end

      def para_todos
        described_class.new(account: account, alvo: alvo, fonte: fonte, conversation_access: ve_tudo, viewer: admin)
                       .payload[:to_see].select { |linha| linha[:can_send_all] }.pluck(:id)
      end

      def reservou(comment_id, pessoa)
        Crm::MetaAdsCommentPerson.create!(account: account, network: 'instagram', post_id: '1790', from_id: pessoa, comment_id: comment_id)
      end

      it 'uma vez por pessoa, pelo primeiro pedido dela; sem saber quem comentou ou fora dos 7 dias, não', :aggregate_failures do
        expect(para_todos).to eq(%w[2 3])
        expect(item('1')).to be_nil
        expect(item('4')).to include(kind: 'material_pending', can_send_private: true, can_send_all: false)
        expect(item('5')).to include(kind: 'material_older', can_send_all: false)
      end

      it 'põe na fila só esses, diz que é a primeira vez e, no segundo toque, não manda outra vez', :aggregate_failures do
        expect(painel.mandar_a_quem_pediu!).to eq(2)

        novo = described_class.new(account: account, alvo: alvo, fonte: fonte, conversation_access: ve_tudo, viewer: admin)
        expect(novo.payload[:queue]).to include(retrying: match_array(%w[2 3]), first_send: true)
        # A ana já está na fila pelo primeiro pedido: o segundo não aparece como quem ainda espera.
        expect(novo.payload[:to_see].pluck(:id)).to eq(%w[4 5])
        expect { novo.mandar_a_quem_pediu! }.to raise_error(described_class::Error, 'comment_not_found')
        expect(Crm::MetaAdsCommentAction.where(action: 'private_reply_waiting').pluck(:comment_id)).to match_array(%w[2 3])
      end

      it 'quem aceitou o convite e não cabe no "para quem" aparece com o botão dele, fora do envio para todos', :aggregate_failures do
        Crm::MetaAdsCommentAction.where(comment_id: '3', action: 'ai_seen')
                                 .update_all(ai_decision: 'material_off_criterion') # rubocop:disable Rails/SkipsModelValidations

        expect(item('3')).to include(kind: 'material_pending', can_send_private: true, can_send_all: false)
        expect(para_todos).to eq(['2'])
      end

      describe 'com quem é próximo do dono (#4009)' do
        before do
          account.enable_features!('contato_relacao', 'agente_sabe_quem_fala')
          create(:contact_inbox, contact: create(:contact, account: account, relacao: :proxima), inbox: inbox, source_id: 'ana')
        end

        it 'o pedido aparece com o botão dele, fora do envio para todos; com a chave desligada, entra', :aggregate_failures do
          expect(item('2')).to include(kind: 'material_pending', can_send_private: true, can_send_all: false, close_person: true)
          expect(item('3')).to include(close_person: false)
          expect(para_todos).to eq(['3'])
          expect(painel.mandar_a_quem_pediu!).to eq(1)
          expect(Crm::MetaAdsCommentAction.where(action: 'private_reply_waiting').pluck(:comment_id)).to eq(['3'])

          account.disable_features!('agente_sabe_quem_fala')
          expect(para_todos).to eq(['2'])
        end

        it 'o recado pessoal não é pedido do material nem entra no envio para todos', :aggregate_failures do
          Crm::MetaAdsCommentAction.where(comment_id: %w[1 2], action: 'ai_seen').update_all(ai_decision: nil) # rubocop:disable Rails/SkipsModelValidations
          acao('2', 'close_person_topic').update!(ai_decision: 'pessoal', ai_confidence: 0.95)

          expect(item('2')).to include(kind: 'close_person', can_send_private: false, can_send_all: false)
          expect(para_todos).to eq(['3'])
        end

        it 'pediu o material e depois a IA leu um recado pessoal: vale o recado, sem o privado', :aggregate_failures do
          acao('2', 'close_person_topic').update!(ai_decision: 'pessoal', ai_confidence: 0.95)

          expect(item('2')).to include(kind: 'close_person', can_send_private: false, can_turn_on_private: false, can_send_all: false)
        end

        it 'recusada pela rede, também fica fora do "Tentar de novo" para todos, com o botão dela', :aggregate_failures do
          recusou('2')
          recusou('3')

          expect(item('2')).to include(kind: 'failed', can_retry: false, can_send_private: true)
          expect(painel.mandar_de_novo!).to eq(1)
          expect(Crm::MetaAdsCommentAction.where(action: 'private_reply_waiting').pluck(:comment_id)).to eq(['3'])
        end

        it 'o pedido que já passou dos 7 dias não esconde o que o botão do cartão ainda resolve' do
          de_quem('5' => 'ana', '1' => 'ana')

          expect(item('1')).to include(kind: 'material_pending', can_send_private: true, can_send_all: false)
        end
      end

      it 'a espera que passou dos 7 dias não esconde o pedido novo da mesma pessoa', :aggregate_failures do
        de_quem('5' => 'ana', '1' => 'ana')
        acao('5', 'private_reply_waiting')

        expect(item('5')).to include(kind: 'expired', can_send_all: false)
        expect(item('1')).to include(kind: 'material_pending', can_send_all: true)
      end

      it 'quem já recebeu por outro comentário sai do número e diz isso; sem confirmação, o dono decide', :aggregate_failures do
        reservou('9', 'ana')
        reservou('8', 'bia')
        acao('9', 'private_reply').confirm!
        acao('8', 'private_reply').attempt!

        expect(para_todos).to be_empty
        expect(item('2')).to include(kind: 'already_sent', can_send_private: false)
        expect(item('3')).to include(kind: 'material_pending', can_send_private: true)
      end

      def recusou(id)
        Crm::MetaAdsCommentAction.where(comment_id: id, action: 'kept_for_owner').delete_all
        acao(id, 'private_reply_failed')
        acao(id, 'owner_private_tried')
      end

      it 'o recusado de quem pediu ganha uma segunda tentativa por todos, e só uma; o botão do cartão continua', :aggregate_failures do
        recusou('3')
        expect(item('3')).to include(kind: 'failed', can_retry: true, can_send_all: false)

        marca = Crm::MetaAdsCommentAction.find_by!(comment_id: '3', action: 'owner_private_tried')
        Crm::MetaAds::ComentariosIa::Registro.tentou_pelo_dono!(marca, enviou: true)
        expect(item('3')).to include(kind: 'failed', can_retry: false, can_send_private: true)
      end

      it 'recusada num comentário, a pessoa não volta pelo outro: aparece uma vez, no recusado', :aggregate_failures do
        recusou('2')

        expect(item('2')).to include(kind: 'failed', can_retry: true)
        expect(item('1')).to be_nil
        expect(para_todos).to eq(['3'])
      end

      it 'recusada de vez num comentário, o outro pedido da pessoa volta a valer', :aggregate_failures do
        recusou('2')
        Crm::MetaAdsCommentAction.where(comment_id: '2', action: 'owner_private_tried')
                                 .update_all(ai_reason: Crm::MetaAds::ComentariosIa::MarcaDoPedido::DE_NOVO) # rubocop:disable Rails/SkipsModelValidations

        expect(item('2')).to include(kind: 'failed', can_retry: false, can_send_private: true)
        expect(item('1')).to include(kind: 'material_pending', can_send_all: true)
      end

      it 'o primeiro pedido que não pode mais receber não esconde o que pode', :aggregate_failures do
        Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: '2', action: 'hide', actor: 'user')

        expect(item('2')).to be_nil
        expect(item('1')).to include(kind: 'material_pending', can_send_all: true)
        expect(para_todos).to match_array(%w[1 3])
      end

      it 'quem saiu da fila porque o privado foi desligado, ou porque é próximo do dono, não conta como recusado' do
        painel.mandar_a_quem_pediu!
        registro = Crm::MetaAds::ComentariosIa::Registro
        { '2' => registro::DESLIGADO_NA_FILA, '3' => registro::PROXIMA_NA_FILA }.each do |id, motivo|
          espera.sair!(inbox.id, id)
          Crm::MetaAdsCommentAction.where(comment_id: id, action: 'private_reply_waiting').delete_all
          Crm::MetaAdsCommentAction.where(comment_id: id, action: 'kept_for_owner').update_all(ai_reason: motivo) # rubocop:disable Rails/SkipsModelValidations
        end

        novo = described_class.new(account: account, alvo: alvo, fonte: fonte, conversation_access: ve_tudo, viewer: admin)
        expect(novo.payload[:queue]).to include(retrying: [], retried: 0, missed: 0)
      end

      it 'com o cuidado só no comentário ou pausado, ninguém', :aggregate_failures do
        care.update!(status: 'paused')
        expect(para_todos).to be_empty
        care.update!(status: 'on', modes: ['comment'])
        expect(para_todos).to be_empty
      end
    end

    describe 'esperava na fila quando o privado foi desligado' do
      before do
        acao('3', 'ai_seen').update!(ai_decision: 'private', ai_confidence: 0.9)
        acao('3', 'kept_for_owner').update!(ai_reason: Crm::MetaAds::ComentariosIa::Registro::DESLIGADO_NA_FILA)
      end

      it 'diz esse motivo e leva a ligar; ligado, dá para mandar; pausado, falta voltar a cuidar', :aggregate_failures do
        expect(item('3')).to include(kind: 'queue_off', can_turn_on_private: true, can_send_private: false)
        care.update!(modes: %w[comment private])
        expect(item('3')).to include(kind: 'queue_off', can_turn_on_private: false, can_send_private: true)
        care.update!(status: 'paused')
        expect(item('3')).to include(kind: 'material_paused', can_send_private: false)
      end

      it 'quem a IA ia atender entra no envio para todos; quem só o dono chamou fica com o botão do cartão', :aggregate_failures do
        care.update!(modes: %w[comment private])
        allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('3').merge(from_id: 'bia')], escondidas: [] })
        expect(item('3')).to include(kind: 'queue_off', can_send_private: true, can_send_all: true)

        [{ ai_confidence: 0.6 }, { ai_decision: 'no_reply', ai_confidence: 0.9 }].each do |mudou|
          Crm::MetaAdsCommentAction.where(comment_id: '3', action: 'ai_seen').update_all(mudou) # rubocop:disable Rails/SkipsModelValidations
          expect(item('3')).to include(kind: 'queue_off', can_send_private: true, can_send_all: false)
        end
      end

      it 'quem já teve a segunda tentativa não volta para o envio para todos quando o privado é religado', :aggregate_failures do
        care.update!(modes: %w[comment private])
        allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('3').merge(from_id: 'bia')], escondidas: [] })
        acao('3', 'owner_private_tried').update!(ai_reason: Crm::MetaAds::ComentariosIa::MarcaDoPedido::DE_NOVO)

        expect(item('3')).to include(kind: 'queue_off', can_send_private: true, can_send_all: false)
        expect { painel.mandar_a_quem_pediu! }.to raise_error(described_class::Error, 'comment_not_found')
      end

      it 'recusado o primeiro envio depois disso, ganha a segunda tentativa por todos, e só uma', :aggregate_failures do
        care.update!(modes: %w[comment private])
        marca = Crm::MetaAds::ComentariosIa::MarcaDoPedido
        acao('3', 'owner_private_tried').update!(ai_reason: marca::SEM_ENVIO)
        comentario = Crm::MetaAdsCommentAction.find_by!(comment_id: '3', action: 'owner_private_tried')
        Crm::MetaAdsCommentAction.where(comment_id: '3', action: 'kept_for_owner').delete_all
        acao('3', 'private_reply_failed')
        marca.acabou!(comentario, enviou: true)
        expect(item('3')).to include(kind: 'failed', can_retry: true)

        marca.acabou!(comentario, enviou: true)
        expect(item('3')).to include(kind: 'failed', can_retry: false)
      end
    end

    it 'conta no número do anúncio' do
      pediu('3')
      Crm::MetaAdsCommentAction.where(comment_id: '3').update_all(ad_id: 'ad-1') # rubocop:disable Rails/SkipsModelValidations

      expect(Crm::MetaAds::ComentariosIa::Esperando.por_anuncio(account.id, ['ad-1'])).to eq('ad-1' => 1)
    end
  end

  it 'sem cuidado gravado, care_id nulo: a tela do passo 1 só anexa depois de ligar (#2487)' do
    care.destroy!

    expect(painel.payload).to include(care: 'off', care_id: nil)
  end

  it 'recebeu no privado e respondeu, pelas conversas que nasceram do cuidado; não era o caso, pelo que a IA leu' do
    conversa(private_reply: true, respondeu: true)
    conversa(private_reply: true)
    conversa(private_reply: nil)
    acao('3', 'ai_seen')

    expect(painel.payload[:results]).to eq(sent: 2, replied: 1, public: 0, skipped: 1)
  end

  it 'a IA não cuidou (Meta ou IA fora do ar, teto, sem certeza): "não cuidei", não "não era o caso"' do
    acao('3', 'ai_seen')
    acao('3', 'ai_unread')

    expect(painel.payload[:to_see].find { |item| item[:id] == '3' }[:kind]).to eq('unread')
  end

  it 'o privado que a Meta não confirmou: "pode ter saído", para o dono conferir no direct' do
    acao('3', 'ai_seen')
    acao('3', 'private_reply_unsure', conversation: conversa(private_reply: nil))

    expect(painel.payload[:to_see].find { |item| item[:id] == '3' }).to include(kind: 'unsure', conversation_path: be_present)
  end

  it 'a pessoa já tinha o privado deste post: "já recebeu", não "não se aplica"; e não há aviso automático para a tela' do
    acao('3', 'ai_seen')
    acao('3', 'private_reply_already')
    account.update!(locale: 'pt_BR')

    payload = painel.payload

    expect(payload[:to_see].find { |item| item[:id] == '3' }[:kind]).to eq('already_sent')
    expect(payload[:results][:skipped]).to eq(0)
    expect(payload).not_to have_key(:automatic_note)
  end

  it 'o que a IA fez em outra conta, com o mesmo id de comentário, não entra' do
    outra = create(:account)
    Crm::MetaAdsCommentAction.record!(account: outra, network: 'instagram', comment_id: '1', action: 'to_you', actor: 'ai')
    Crm::MetaAdsCommentAction.record!(account: outra, network: 'instagram', comment_id: '6', action: 'hide', actor: 'ai')

    payload = painel.payload

    expect(payload[:to_see].find { |item| item[:id] == '1' }[:kind]).to eq('waiting')
    expect(payload[:hidden]).to be_empty
  end

  it 'sem ver a conversa, sem o caminho dela' do
    acao('1', 'to_you', conversation: conversa(private_reply: nil))
    sem_ver = described_class.new(account: account, alvo: alvo, fonte: fonte, conversation_access: ->(_c) { false },
                                  viewer: admin)

    expect(sem_ver.payload[:to_see].first[:conversation_path]).to be_nil
  end

  describe 'no Facebook (#2307)' do
    let(:pagina) { create(:inbox, account: account, channel: build(:channel_facebook_page, account: account)) }
    let(:permissao) { instance_double(Crm::MetaAds::ComentariosIa::Rede::PermissaoDoMessenger, liberada?: false) }
    let(:facebook) do
      described_class.new(account: account, alvo: alvo.merge('networks' => ['facebook']), fonte: fonte, conversation_access: ve_tudo,
                          viewer: admin)
    end

    before do
      allow(fonte).to receive(:redes).and_return({ 'facebook' => { inbox_id: pagina.id, post_id: '1790' } })
      allow(Crm::MetaAds::ComentariosIa::Rede::PermissaoDoMessenger).to receive(:new).with(pagina.channel).and_return(permissao)
    end

    it 'o privado está liberado na Página com a pages_messaging concedida, não por flag da conta' do
      account.enable_features!('meta_ads_comentarios_privado_facebook')
      expect(facebook.payload[:private_available]).to be(false)

      allow(permissao).to receive(:liberada?).and_return(true)
      expect(facebook.payload[:private_available]).to be(true)
    end

    it 'sem a caixa da Página no alvo, o privado não está liberado' do
      allow(fonte).to receive(:redes).and_return({})
      allow(permissao).to receive(:liberada?).and_return(true)

      expect(facebook.payload[:private_available]).to be(false)
    end

    it 'o privado que a Meta recusou por permissão fica com o dono, dizendo isso (no_permission); outra recusa, failed' do
      linhas = [linha('1'), linha('2'), linha('3')].map { |item| item.merge(network: 'facebook') }
      allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: linhas,
                                                 escondidas: [] })
      { '1' => [230, nil], '2' => [10, 2_018_278], '3' => [10, nil] }.each do |id, (codigo, subcodigo)|
        Crm::MetaAdsCommentAction.record!(account: account, network: 'facebook', comment_id: id, action: 'ai_seen', actor: 'ai')
        Crm::MetaAdsCommentAction.record!(account: account, network: 'facebook', comment_id: id, action: 'private_reply_failed', actor: 'ai',
                                          meta_error_code: codigo, meta_error_subcode: subcodigo)
      end

      expect(facebook.payload[:to_see].map { |item| [item[:id], item[:kind]] }).to eq([%w[1 no_permission], %w[2 failed], %w[3 no_permission]])
    end
  end

  it 'no Facebook, a pergunta que era o caso fica com o dono (no_private), não como "não se aplica"' do
    allow(fonte).to receive(:redes).and_return({})
    facebook = described_class.new(account: account, alvo: alvo.merge('networks' => ['facebook']), fonte: fonte, conversation_access: ve_tudo,
                                   viewer: admin)
    allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1').merge(network: 'facebook')], escondidas: [] })
    Crm::MetaAdsCommentAction.record!(account: account, network: 'facebook', comment_id: '1', action: 'ai_seen', actor: 'ai')
    Crm::MetaAdsCommentAction.record!(account: account, network: 'facebook', comment_id: '1', action: 'kept_for_owner', actor: 'ai')

    payload = facebook.payload

    expect(payload[:to_see].map { |item| [item[:id], item[:kind]] }).to eq([%w[1 no_private]])
    expect(payload[:results][:skipped]).to eq(0)
  end

  it '"respondeu" olha só as conversas enviadas (EXISTS), sem varrer as mensagens da conta' do
    conversa(private_reply: true, respondeu: true)
    consultas = []
    contar = ->(*, payload) { consultas << payload[:sql] if payload[:sql].include?('messages') }

    ActiveSupport::Notifications.subscribed(contar, 'sql.active_record') { described_class.resultados(account, [care], admin) }

    expect(consultas).to all(include('EXISTS'))
    expect(consultas.join).not_to include('IN (SELECT "messages"."conversation_id"')
    expect(described_class.resultados(account, [care], admin)).to eq(care.id => { sent: 1, replied: 1, public: 0 })
  end

  it 'vários cuidados em duas consultas (enviadas e respondidas), com zero para quem não tem nada' do
    conversa(private_reply: true, respondeu: true)
    outro = create(:crm_meta_ads_comment_care, account: account, target_kind: 'post', target_id: '1791', offer: nil, para_quem: 'Quem pedir')
    # Fork (upgrade 4.20.1, #3120): create the viewer outside the count. Created inside it, the account_users INSERT
    # carries the new `accepts_conversations` column (upstream #16342) and would be counted as a conversations query.
    viewer = admin
    consultas = []
    contar = ->(*, payload) { consultas << payload[:sql] if payload[:sql].include?('conversations') }

    resultado = ActiveSupport::Notifications.subscribed(contar, 'sql.active_record') do
      described_class.resultados(account, [care, outro], viewer)
    end

    expect(resultado).to eq(care.id => { sent: 1, replied: 1, public: 0 }, outro.id => { sent: 0, replied: 0, public: 0 })
    expect(consultas.size).to eq(2)
  end

  it 'conta só as conversas que quem abre a tela vê' do
    conversa(private_reply: true, respondeu: true)
    agente = create(:user, account: account, role: :agent)
    outra_caixa = create(:inbox, account: account)
    create(:inbox_member, user: agente, inbox: outra_caixa)

    expect(described_class.resultados(account, [care], agente)).to eq(care.id => { sent: 0, replied: 0, public: 0 })

    create(:inbox_member, user: agente, inbox: inbox)
    expect(described_class.resultados(account, [care], agente)).to eq(care.id => { sent: 1, replied: 1, public: 0 })
  end

  describe 'chegaram antes de ligar' do
    before { care.update!(started_at: 2.days.ago) }

    it 'só é "antes" o que chegou antes de ligar; o que chegou depois e a IA ainda não leu fica na fila dela, até 10 min' do
      allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', dias: 3), linha('2', momento: 9.minutes.ago),
                                                                           linha('3', dias: 1), linha('4', dias: 9)], escondidas: [] })
      acao('3', 'ai_seen')

      payload = painel.payload

      expect(payload[:to_see].map { |item| [item[:id], item[:kind]] }).to eq([%w[1 waiting], %w[3 skipped], %w[4 older]])
      expect(payload).to include(unanswered: 1, older: 1)
    end

    # #4059: a régua do número no cartão de Seus posts é a da fila (QuemEspera).
    it 'cada item diz se espera o dono agora: o antigo não, o lido sem pedir só no comentário não, o de antes não enquanto a IA lê' do
      allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', dias: 3), linha('3', dias: 1), linha('4', dias: 9)],
                                                 escondidas: [] })
      acao('3', 'ai_seen')

      expect(painel.payload[:to_see].to_h { |item| [item[:id], item[:waiting]] }).to eq('1' => true, '3' => true, '4' => false)
      care.update!(modes: ['comment'], read_old_at: 1.minute.ago)
      novo = described_class.new(account: account, alvo: alvo, fonte: fonte, conversation_access: ve_tudo, viewer: admin)
      expect(novo.payload[:to_see].to_h { |item| [item[:id], item[:waiting]] }).to eq('1' => false, '3' => false, '4' => false)
    end

    # #2519: nada some em silêncio. O evento pode não ter chegado (ou o job, morrido): sem nenhuma ação da IA em 10 min,
    # o comentário vem para o dono, com o selo de que a IA não o pegou.
    it 'chegou depois de ligar e a IA não fez nada em 10 min: fica com o dono (not_caught)' do
      chegou = 11.minutes.ago
      allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', momento: chegou), linha('2', momento: 9.minutes.ago),
                                                                           linha('3', momento: 2.hours.ago)], escondidas: [] })
      acao('3', 'ai_seen')

      to_see = painel.payload[:to_see]
      expect(to_see.map { |item| [item[:id], item[:kind]] }).to eq([%w[1 not_caught], %w[3 skipped]])
      # A tela mostra há quanto tempo a pessoa espera ("há 11 minutos").
      expect(to_see.first[:created_time]).to eq(chegou.iso8601)
    end

    it 'o que a pessoa já respondeu, escondeu ou apagou pela plataforma não é "não vi a tempo"' do
      allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', momento: 1.hour.ago), linha('2', momento: 1.hour.ago)],
                                                 escondidas: [] })
      Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: '1', action: 'reply', actor: 'user',
                                        user: admin)

      expect(painel.payload[:to_see].map { |item| [item[:id], item[:kind]] }).to eq([%w[2 not_caught]])
    end

    # #2454: "Os N que já estão aqui" do Ligar conta também as respostas de cliente, só com a flag meta_ads_comentarios_ia.
    it 'as respostas de cliente entram no "Ler e mandar" só com a flag meta_ads_comentarios_ia' do
      respostas = [linha('1a', dias: 3).merge(parent_id: '1'), linha('2a', dias: 1).merge(parent_id: '2')]
      allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', dias: 3), linha('2', momento: 5.minutes.ago)], escondidas: [],
                                                 respostas_que_esperam: respostas })

      expect(painel.payload).to include(unanswered: 1, older: 0)

      account.enable_features!(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)
      payload = described_class.new(account: account.reload, alvo: alvo, fonte: fonte, conversation_access: ve_tudo, viewer: admin).payload
      expect(payload).to include(unanswered: 2, older: 0)
      expect(payload[:to_see].pluck(:id)).to eq(%w[1])
    end

    it 'cuidado pausado: o que chegou depois de ligar e a IA não leu fica com o dono (paused), não some' do
      care.update!(status: 'paused')
      allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', dias: 3), linha('2', dias: 1)], escondidas: [] })

      expect(painel.payload[:to_see].map { |item| [item[:id], item[:kind]] }).to eq([%w[1 waiting], %w[2 paused]])
    end

    it 'religar recomeça a contar daqui: o que chegou com o cuidado pausado vira "antes de ligar" e o "Ler e mandar" volta' do
      care.update!(status: 'paused', read_old_at: 1.day.ago)
      allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('2', dias: 1)], escondidas: [] })

      painel.salvar!(message: care.message, para_quem: care.para_quem, phrases: care.phrases, status: 'on', user: nil)

      expect(care.reload).to have_attributes(status: 'on', read_old_at: nil, started_at: be_within(5.seconds).of(Time.current))
      expect(painel.payload[:to_see].map { |item| [item[:id], item[:kind]] }).to eq([%w[2 waiting]])
    end

    it 'salvar com o cuidado já ligado não mexe no começo' do
      inicio = care.started_at

      painel.salvar!(message: care.message, para_quem: care.para_quem, phrases: care.phrases, status: 'on', user: nil)

      expect(care.reload.started_at).to be_within(1.second).of(inicio)
    end
  end

  describe '#salvar!' do
    let(:alvo_novo) { alvo.merge('post_id' => '1791') }
    let(:corpo) { { message: 'Oi', para_quem: 'Quem pedir', phrases: ['Te chamei'], status: 'on', user: nil } }

    # #2520: o Facebook só manda o comentário com o `feed` da Página assinado; o Instagram não precisa.
    it 'ligar um cuidado do Facebook assina o feed da Página; o do Instagram não' do
      account.enable_features!('meta_ads_comentarios_facebook')
      pagina = create(:channel_facebook_page, account: account, page_id: '555')
      alvo_fb = { 'kind' => 'post', 'perfil' => "facebook-#{pagina.inbox.id}", 'post_id' => '555_1', 'networks' => ['facebook'],
                  'inbox_id' => pagina.inbox.id }
      facebook = described_class.new(account: account, alvo: alvo_fb, fonte: fonte, conversation_access: ve_tudo, viewer: admin)

      expect { facebook.salvar!(**corpo) }.to have_enqueued_job(Crm::MetaAds::ComentariosIa::AssinarFeedJob).with(account.id, '555')
      expect { painel.salvar!(**corpo) }.not_to have_enqueued_job(Crm::MetaAds::ComentariosIa::AssinarFeedJob)
    end

    it 'duas abas ligando o mesmo post ao mesmo tempo: a segunda relê o cuidado e aplica por cima, sem erro' do
      aba1 = described_class.new(account: account, alvo: alvo_novo, fonte: fonte, conversation_access: ve_tudo, viewer: admin)
      aba2 = described_class.new(account: account, alvo: alvo_novo, fonte: fonte, conversation_access: ve_tudo, viewer: admin)
      aba2.cuidado # a aba 2 leu antes de a aba 1 gravar
      aba1.salvar!(**corpo)

      expect { aba2.salvar!(**corpo, message: 'Oi de novo') }.not_to raise_error
      expect(Crm::MetaAdsCommentCare.where(target_id: '1791').sole.message).to eq('Oi de novo')
    end

    it 'a corrida que passa da validação e para no índice único (RecordNotUnique) também relê e aplica' do
      aba = described_class.new(account: account, alvo: alvo_novo, fonte: fonte, conversation_access: ve_tudo, viewer: admin)
      outra = create(:crm_meta_ads_comment_care, account: account, target_kind: 'post', target_id: '1791')
      chamadas = 0
      allow(Crm::MetaAdsCommentCare).to receive(:find_by).and_wrap_original do |original, *args, **kwargs|
        chamadas += 1
        chamadas == 1 ? nil : original.call(*args, **kwargs)
      end
      allow_any_instance_of(Crm::MetaAdsCommentCare).to receive(:valid?).and_return(true) # rubocop:disable RSpec/AnyInstance

      aba.salvar!(**corpo)

      expect(outra.reload.message).to eq('Oi')
    end
  end

  describe '#ler_antigos!' do
    it 'a fila recusou o job: a marca sai e o erro sobe, para o dono tentar de novo' do
      allow(Crm::MetaAds::ComentariosIa::LerAntigosJob).to receive(:perform_later).and_raise(RedisClient::CannotConnectError)

      expect { painel.ler_antigos! }.to raise_error(RedisClient::CannotConnectError)
      expect(care.reload.read_old_at).to be_nil
    end

    it 'trava atômica: duas chamadas ao mesmo tempo põem um job só' do
      outra_aba = described_class.new(account: account, alvo: alvo, fonte: fonte, conversation_access: ve_tudo, viewer: admin)
      painel.cuidado
      outra_aba.cuidado
      painel.ler_antigos!

      expect { outra_aba.ler_antigos! }.to raise_error(described_class::Error, 'already_read')
      expect(Crm::MetaAds::ComentariosIa::LerAntigosJob).to have_been_enqueued.once
    end
  end

  describe 'o anúncio cujo criativo mudou de post' do
    let(:alvo_do_anuncio) { { 'kind' => 'ad', 'ad_id' => '120', 'networks' => %w[instagram facebook], 'post_ids' => %w[17911 555_777] } }
    let!(:do_anuncio) do
      create(:crm_meta_ads_comment_care, account: account, target_kind: 'ad', target_id: '120', post_ids: %w[17900], network: 'instagram')
    end

    it 'ao ler, o cuidado passa a ter os posts e as redes de agora: o motor acha o comentário do post novo' do
      described_class.new(account: account, alvo: alvo_do_anuncio, fonte: fonte, conversation_access: ve_tudo, viewer: admin).payload

      expect(do_anuncio.reload).to have_attributes(post_ids: %w[17911 555_777], network: 'both')
      expect(Crm::MetaAdsCommentCare.cuidando(account_id: account.id, network: 'instagram', post_id: '17911', ad_id: nil)).to eq(do_anuncio)
    end

    it 'o cuidado mudou depois de lido (um salvar! ao mesmo tempo): não sobrescreve' do
      tela = described_class.new(account: account, alvo: alvo_do_anuncio, fonte: fonte, conversation_access: ve_tudo, viewer: admin)
      tela.cuidado
      do_anuncio.update_columns(post_ids: %w[17922], network: 'instagram') # rubocop:disable Rails/SkipsModelValidations

      tela.payload

      expect(do_anuncio.reload.post_ids).to eq(%w[17922])
    end

    it 'sem mudança, não grava' do
      do_anuncio.update!(post_ids: %w[17911 555_777], network: 'both')

      expect do
        described_class.new(account: account, alvo: alvo_do_anuncio, fonte: fonte, conversation_access: ve_tudo, viewer: admin).payload
      end.not_to(change { do_anuncio.reload.updated_at })
    end
  end

  it 'leitura que não ficou pronta: o cuidado vem, sem a lista' do
    allow(fonte).to receive(:ler).and_return({ status: 'needs_permission', linhas: [], escondidas: [] })

    expect(painel.payload).to include(status: 'needs_permission', care: 'on', to_see: [], hidden: [])
  end

  it 'anúncio nas duas redes com uma só lida (#2522): a lista da rede que leu e o status de cada rede, para a tela avisar' do
    allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', dias: 3)], escondidas: [],
                                               status_das_redes: { 'instagram' => 'ready', 'facebook' => 'needs_login' } })

    payload = painel.payload

    expect(payload).to include(status: 'ready', network_status: { 'instagram' => 'ready', 'facebook' => 'needs_login' })
    expect(payload[:to_see].pluck(:id)).to eq(%w[1])
  end

  it 'comentários recentes que não deu para ler (#4059): a tela sabe, e quem não veio não é dado como apagado' do
    allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', dias: 3)], escondidas: [], incompleta: 'failed' })

    expect(painel.payload).to include(status: 'ready', unread_recent: 'failed', read_until: nil)
    expect { painel.mandar_privado!('2') }.to raise_error(described_class::Error, 'meta_unavailable')
  end
end
