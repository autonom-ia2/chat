require 'rails_helper'

# #4010: passar das 750 respostas privadas por hora da Meta não pode deixar ninguém sem o que pediu. Com o Registro, a fila e o banco
# de verdade; só a Meta e a IA são trocadas.
RSpec.describe Crm::MetaAds::ComentariosIa::EsperaDoLimite do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let!(:care) { create(:crm_meta_ads_comment_care, account: account, target_id: '1790') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:avaliacao) { Crm::MetaAds::ComentariosIa::Classificador::Avaliacao.new(chave: 'private', escolha: 'private', certeza: 0.9) }
  let(:classificador) { instance_double(Crm::MetaAds::ComentariosIa::Classificador, avaliar!: avaliacao) }
  let(:aceito) { Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: true, conversation: conversation) }
  let(:no_limite) { Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, erro: 'meta_unavailable', codigo: 80_002, http: 400) }
  # O que a Meta responde ao privado de cada comentário, e a ordem em que foi chamada.
  let(:resposta_da_meta) { Hash.new { |hash, id| hash[id] = no_limite } }
  let(:mandados) { [] }
  # O comentário como a Meta o lê agora.
  let(:lido) { { text: 'Quero!', from_name: 'ana' } }

  def comentario(comment_id, from_id: "pessoa-#{comment_id}", quando: 1.minute.ago)
    Crm::MetaAds::ComentariosIa::Comentario.new(network: 'instagram', account_id: account.id, inbox_id: inbox.id, post_id: '1790',
                                                comment_id: comment_id, from_id: from_id, created_time: quando)
  end

  # Como o CuidarJob, que recebe cada comentário novo.
  def comenta(comment_id, **)
    Crm::MetaAds::ComentariosIa::Cuidar.new(comentario(comment_id, **), classificador: classificador).call
  end

  def acoes(comment_id)
    Crm::MetaAdsCommentAction.where(account_id: account.id, comment_id: comment_id).pluck(:action)
  end

  # A Meta volta a aceitar, e a pausa da fila acaba. A conversa nasce aqui, fora do `perform_enqueued_jobs`: dentro dele, o job da
  # foto do contato iria ao Gravatar.
  def meta_volta(caixa = inbox)
    envio = aceito
    resposta_da_meta.default_proc = proc { |hash, id| hash[id] = envio }
    resposta_da_meta.clear
    Redis::Alfred.delete("#{described_class::PREFIXO}::FECHADA::#{caixa.id}")
  end

  # Entra na fila com a caixa aberta: a vez chega na hora.
  def entra(comment_id, **)
    perform_enqueued_jobs { described_class.entrar!(comentario(comment_id), care: care, decisao: 'private', **) }
  end

  def varrer
    perform_enqueued_jobs { Crm::MetaAds::ComentariosIa::EsperaDoLimiteVarreduraJob.perform_later }
  end

  def limpar_a_fila
    chaves = []
    Redis::Alfred.scan_each(match: "#{described_class::PREFIXO}::*") { |chave| chaves << chave }
    chaves.each { |chave| Redis::Alfred.delete(chave) }
  end

  before do
    limpar_a_fila
    # O Redis de pé, com a fila inteira.
    Redis::Alfred.set(described_class::PRONTA, 1)
    account.enable_features!(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)
    allow(Crm::MetaAds::ComentariosIa::Escrita).to receive(:ligada?).and_return(false)
    allow(Crm::MetaAds::ComentariosIa::Rede).to receive(:para) do |_inbox, item|
      rede = instance_double(Crm::MetaAds::ComentariosIa::Rede::Instagram, responder: true, privado_disponivel?: true, legenda: nil,
                                                                           ler_pai: nil, ler: lido.dup)
      allow(rede).to receive(:privado) do
        mandados << item.comment_id
        resposta_da_meta[item.comment_id]
      end
      rede
    end
  end

  after { limpar_a_fila }

  # O defeito: antes do conserto, o comentário virava `private_reply_failed` ("não consegui mandar") e a pessoa ficava sem nada.
  it 'comentário comum, limite da Meta: a pessoa espera, não fica com o dono, e recebe quando a Meta volta', :aggregate_failures do
    comenta('c-1')

    expect(acoes('c-1')).to contain_exactly('ai_seen', 'private_reply_waiting')
    expect(account.conversations.count).to eq(0)

    meta_volta
    varrer

    expect(mandados).to eq(%w[c-1 c-1])
    expect(acoes('c-1')).to eq(['ai_seen'])
    expect(described_class.caixas).to be_empty
    expect(conversation.reload.additional_attributes.dig('meta_ads_comment', 'private_reply')).to be(true)
  end

  describe 'quem comentou é próximo do dono (#4009)' do
    let(:contact) { create(:contact, account: account, relacao: :proxima) }
    let(:assunto) { { 'assunto' => 'empresa', 'certeza' => 0.95 } }
    let(:pergunta) { instance_double(Crm::MetaAds::ComentariosIa::AssuntoPessoal, avaliar: assunto) }

    before do
      account.enable_features!('contato_relacao', 'agente_sabe_quem_fala')
      create(:contact_inbox, contact: contact, inbox: inbox, source_id: 'pessoa-c-1')
      allow(Crm::MetaAds::ComentariosIa::AssuntoPessoal).to receive(:new).and_return(pergunta)
    end

    def pessoa_reservada? = Crm::MetaAdsCommentPerson.exists?(comment_id: 'c-1')

    it 'o pedido espera e sai na vez, sem perguntar o assunto de novo', :aggregate_failures do
      comenta('c-1')
      expect(pessoa_reservada?).to be(true)

      meta_volta
      varrer

      expect(mandados).to eq(%w[c-1 c-1])
      expect(pergunta).to have_received(:avaliar).once
    end

    it 'editado enquanto esperava: fica com o dono, sem o material, e a pessoa não fica presa', :aggregate_failures do
      comenta('c-1')
      mandados.clear
      lido[:text] = 'Saudade de vocês!'

      meta_volta
      varrer

      expect(mandados).to be_empty
      expect(acoes('c-1')).to contain_exactly('ai_seen', 'close_person_topic', 'ai_unread')
      expect(pessoa_reservada?).to be(false)
      expect(described_class.caixas).to be_empty
    end

    context 'when the person is marked as close while waiting' do
      let(:contact) { create(:contact, account: account, relacao: :interessado) }
      let(:assunto) { { 'assunto' => 'pessoal', 'certeza' => 0.95 } }

      it 'o assunto é perguntado na vez, e o recado pessoal fica com o dono', :aggregate_failures do
        comenta('c-1')
        mandados.clear
        contact.update!(relacao: :proxima)

        meta_volta
        varrer

        expect(mandados).to be_empty
        expect(acoes('c-1')).to contain_exactly('ai_seen', 'close_person_topic', 'kept_for_owner')
        expect(pessoa_reservada?).to be(false)
      end
    end

    it 'o que o dono pediu sai, sem pergunta nenhuma', :aggregate_failures do
      meta_volta
      entra('c-1', de_novo: true)

      expect(mandados).to eq(['c-1'])
      expect(pergunta).not_to have_received(:avaliar)
    end
  end

  it 'todos os códigos de limite da Meta, e o HTTP 429, esperam' do
    envios = Crm::MetaAds::ComentariosIa::LimiteDaMeta::CODIGOS.map { |codigo| { codigo: codigo } } << { http: 429 }
    envios.each_with_index do |dados, indice|
      resposta_da_meta["l-#{indice}"] = Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, erro: 'meta_refused', **dados)
      comenta("l-#{indice}")
      limpar_a_fila
    end

    expect(Crm::MetaAdsCommentAction.where(action: 'private_reply_waiting').count).to eq(envios.size)
    expect(Crm::MetaAdsCommentAction.where(action: 'private_reply_failed')).to be_empty
  end

  it 'recebem na ordem em que comentaram, sem a IA decidir de novo' do
    comenta('terceiro', quando: 1.minute.ago)
    comenta('primeiro', quando: 3.minutes.ago)
    comenta('segundo', quando: 2.minutes.ago)
    mandados.clear

    meta_volta
    varrer

    expect(mandados).to eq(%w[primeiro segundo terceiro])
    expect(classificador).to have_received(:avaliar!).exactly(3).times
  end

  it 'quem comenta com a fila aberta não passa na frente, e a IA não escreve antes da vez dele', :aggregate_failures do
    comenta('c-1', quando: 2.minutes.ago)
    resposta_da_meta['novo'] = aceito
    allow(Crm::MetaAds::ComentariosIa::Escrita).to receive_messages(ligada?: true, new: nil)
    comenta('novo')
    allow(Crm::MetaAds::ComentariosIa::Escrita).to receive(:ligada?).and_return(false)

    expect(mandados).to eq(['c-1'])
    expect(Crm::MetaAds::ComentariosIa::Escrita).not_to have_received(:new)
    expect(acoes('novo')).to contain_exactly('ai_seen', 'private_reply_waiting')

    mandados.clear
    meta_volta
    varrer
    expect(mandados).to eq(%w[c-1 novo])
  end

  it 'caixa em pausa e sem ninguém na fila: quem chega espera, sem gastar IA nem chamar a Meta', :aggregate_failures do
    described_class.fechar!(inbox.id)
    resposta_da_meta['novo'] = aceito
    comenta('novo')

    expect(mandados).to be_empty
    expect(acoes('novo')).to contain_exactly('ai_seen', 'private_reply_waiting')

    meta_volta
    varrer
    expect(mandados).to eq(['novo'])
  end

  it 'na vez, o comentário lido é do próprio perfil: não manda para a própria conta', :aggregate_failures do
    comenta('c-1')
    meta_volta
    mandados.clear
    allow_any_instance_of(Crm::MetaAds::ComentariosIa::CuidarDaEspera).to receive(:da_conta?).and_return(true) # rubocop:disable RSpec/AnyInstance

    varrer

    expect(mandados).to be_empty
    expect(acoes('c-1')).to eq(['ai_seen'])
  end

  it 'a fila de uma caixa não segura outra' do
    comenta('c-1')
    outra = create(:inbox, account: account)
    resposta_da_meta['na-outra'] = aceito

    item = comentario('na-outra').tap { |novo| novo.inbox_id = outra.id }
    Crm::MetaAds::ComentariosIa::Cuidar.new(item, classificador: classificador).call

    expect(mandados).to eq(%w[c-1 na-outra])
  end

  it 'post que viralizou não segura o outro post da mesma caixa: um de cada por vez' do
    outro = create(:crm_meta_ads_comment_care, account: account, target_id: '1791')
    comenta('a-1', quando: 9.minutes.ago)
    %w[a-2 a-3 a-4].each_with_index { |id, indice| comenta(id, quando: (8 - indice).minutes.ago) }
    described_class.entrar!(comentario('b-1').tap { |item| item.post_id = '1791' }, care: outro, decisao: 'private')
    meta_volta
    mandados.clear

    varrer

    expect(mandados).to match_array(%w[a-1 a-2 a-3 a-4 b-1])
    expect(mandados.index('b-1')).to be < mandados.index('a-3')
    expect(mandados - ['b-1']).to eq(%w[a-1 a-2 a-3 a-4])
  end

  it 'o ritmo: no máximo POR_MINUTO por minuto, e a caixa se marca para continuar no seguinte', :aggregate_failures do
    stub_const("#{described_class}::POR_MINUTO", 2)
    travel_to(Time.current.beginning_of_minute)
    3.times { |indice| comenta("c-#{indice}", quando: (5 - indice).minutes.ago) }
    meta_volta
    mandados.clear

    varrer
    expect(mandados).to eq(%w[c-0 c-1])
    expect(performed_jobs.count { |job| job[:job] == Crm::MetaAds::ComentariosIa::EsperaDoLimiteVarreduraJob && job[:at] }).to eq(1)

    travel_to(1.minute.from_now)
    perform_enqueued_jobs { Crm::MetaAds::ComentariosIa::EsperaDoLimiteVarreduraJob.perform_later(inbox.id) }
    expect(mandados).to eq(%w[c-0 c-1 c-2])
  end

  it 'o Redis se perde no meio da fila: todos recebem, na ordem, uma vez só, e nada vira trabalho do dono', :aggregate_failures do
    %w[c-1 c-2 c-3].each_with_index { |id, indice| comenta(id, quando: (5 - indice).minutes.ago) }
    meta_volta
    %w[c-2 c-3].each { |id| resposta_da_meta[id] = no_limite }
    varrer
    expect(acoes('c-1')).to eq(['ai_seen'])

    limpar_a_fila
    meta_volta
    mandados.clear
    varrer
    varrer

    expect(mandados).to eq(%w[c-2 c-3])
    expect(Crm::MetaAdsCommentAction.where(account: account).pluck(:action).uniq).to eq(['ai_seen'])
  end

  it 'o Redis se perde e alguém comenta antes de a fila ser refeita: ninguém passa na frente, e ninguém sai fora da ordem', :aggregate_failures do
    stub_const("#{described_class}::LOTE", 1)
    comenta('c-2', quando: 4.minutes.ago)
    comenta('c-1', quando: 5.minutes.ago)
    limpar_a_fila
    meta_volta
    mandados.clear

    comenta('novo')
    described_class.chamar(inbox.id)
    expect(mandados).to be_empty
    expect(acoes('novo')).to contain_exactly('ai_seen', 'private_reply_waiting')
    expect(described_class.gente_na_vez?(create(:inbox, account: account).id)).to be(false)
    expect(Crm::MetaAds::ComentariosIa::RefazerAFilaJob).to have_been_enqueued.once

    perform_enqueued_jobs { Crm::MetaAds::ComentariosIa::RefazerAFilaJob.perform_later }
    expect(mandados).to eq(%w[c-1 c-2 novo])
  end

  it 'o Redis perde só uma parte da fila: quem ficou sem lista volta para ela, e recebe uma vez só', :aggregate_failures do
    %w[c-1 c-2].each_with_index { |id, indice| comenta(id, quando: (5 - indice).minutes.ago) }
    meta_volta
    mandados.clear
    ["FILA::#{inbox.id}::#{care.id}", "POSTS::#{inbox.id}", 'CAIXAS'].each { |nome| Redis::Alfred.delete("#{described_class::PREFIXO}::#{nome}") }

    2.times { varrer }

    expect(mandados).to eq(%w[c-1 c-2])
    expect(acoes('c-1') + acoes('c-2')).to eq(%w[ai_seen ai_seen])
  end

  it 'refazer a fila não segura quem chega por causa de alguém adiado', :aggregate_failures do
    comenta('c-1')
    meta_volta
    described_class.sair!(inbox.id, 'c-1')
    described_class.por!([described_class::Lugar.new(comentario: comentario('c-1'), care_id: care.id, decisao: 'private')])
    allow(Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob).to receive(:perform_later)
    described_class.chamar(inbox.id)
    described_class.comecar!(inbox.id, 'c-1')
    described_class.adiar!(inbox.id, 'c-1')
    described_class.terminou!(inbox.id, 'c-1')

    Crm::MetaAds::ComentariosIa::RefazerAFila.new.call

    expect(Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob).to have_received(:perform_later).once
    expect(described_class.gente_na_vez?(inbox.id)).to be(false)
  end

  it 'o limite chega com outros envios já chamados: eles voltam para a fila, sem gastar IA nem Meta', :aggregate_failures do
    comenta('c-1', quando: 3.minutes.ago)
    comenta('c-2', quando: 2.minutes.ago)
    meta_volta
    described_class.abriu!(inbox.id)
    mandados.clear
    allow(Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob).to receive(:perform_later)
    described_class.chamar(inbox.id)
    resposta_da_meta['c-1'] = no_limite

    %w[c-1 c-2].each { |id| Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob.perform_now(inbox.id, id) }

    expect(mandados).to eq(['c-1'])
    expect(acoes('c-2')).to contain_exactly('ai_seen', 'private_reply_waiting')
    expect(described_class.gente_na_vez?(inbox.id)).to be(true)
  end

  it 'fila grande de vencidos: uma leva em andamento por caixa, sem job por pessoa, e quem está no prazo sai antes', :aggregate_failures do
    stub_const("#{described_class}::LOTE", 2)
    vencidos = -> { Crm::MetaAdsCommentAction.where(action: 'private_reply_expired').count }
    5.times { |indice| comenta("v-#{indice}", quando: 6.days.ago) }
    comenta('c-1', quando: 1.day.ago)
    meta_volta
    mandados.clear
    ja_vencidos = nil
    resposta_da_meta['c-1'] = aceito

    travel_to(2.days.from_now) do
      allow(described_class).to receive(:tirar_vencidos!).and_wrap_original do |original, caixa|
        ja_vencidos = [vencidos.call, mandados.dup]
        # Outra varredura no meio desta leva não começa a dela.
        Crm::MetaAds::ComentariosIa::EsperaDoLimiteVarreduraJob.perform_now
        original.call(caixa)
      end
      varrer

      expect(described_class).to have_received(:tirar_vencidos!).once
      expect(ja_vencidos).to eq([0, ['c-1']])
      expect(vencidos.call).to eq(2)
      expect(performed_jobs.count { |job| job[:job] == Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob }).to eq(1)

      2.times { varrer }
    end

    expect(vencidos.call).to eq(5)
    expect(described_class.caixas).to be_empty
    expect(described_class.gente_na_vez?(inbox.id)).to be(false)
  end

  it 'a varredura morre no meio da leva de vencidos: quem faltou volta, e nenhum se perde' do
    %w[v-1 v-2].each { |id| comenta(id, quando: 6.days.ago) }
    meta_volta
    travel_to(2.days.from_now) { described_class.tirar_vencidos!(inbox.id) }

    travel_to(2.days.from_now + 6.minutes) { 2.times { varrer } }

    expect(Crm::MetaAdsCommentAction.where(action: 'private_reply_expired').pluck(:comment_id)).to match_array(%w[v-1 v-2])
  end

  it 'o cuidado é apagado e o Redis se perde: a espera acaba, e a pessoa fica livre', :aggregate_failures do
    comenta('c-1')
    care.destroy!
    limpar_a_fila
    meta_volta
    mandados.clear

    varrer

    expect(mandados).to be_empty
    expect(acoes('c-1')).to eq(['ai_seen'])
    expect(Crm::MetaAdsCommentPerson.where(account: account)).to be_empty
  end

  it 'o Redis cai na hora do limite: a pessoa já está no banco, a leitura dela fica, e recebe quando ele volta', :aggregate_failures do
    allow(described_class).to receive(:fechar!).and_raise(Redis::CannotConnectError)
    expect { comenta('c-1') }.not_to raise_error
    expect(acoes('c-1')).to contain_exactly('ai_seen', 'private_reply_waiting')

    allow(described_class).to receive(:fechar!).and_call_original
    meta_volta
    mandados.clear
    varrer

    expect(mandados).to eq(['c-1'])
    expect(acoes('c-1')).to eq(['ai_seen'])
  end

  it 'o banco falha ao gravar a espera depois da recusa por limite: a leitura sai, e o job tenta de novo', :aggregate_failures do
    allow(Crm::MetaAds::ComentariosIa::Registro).to receive(:gravar_esperas!).and_raise(ActiveRecord::ConnectionNotEstablished)
    expect { comenta('c-1') }.to raise_error(ActiveRecord::ConnectionNotEstablished)
    expect(acoes('c-1')).to be_empty

    allow(Crm::MetaAds::ComentariosIa::Registro).to receive(:gravar_esperas!).and_call_original
    meta_volta
    mandados.clear
    comenta('c-1')

    expect(mandados).to eq(['c-1'])
  end

  it 'os vencidos de um post que segue ligado não gastam o ritmo de quem ainda pode receber', :aggregate_failures do
    stub_const("#{described_class}::POR_MINUTO", 1)
    3.times { |indice| comenta("v-#{indice}", quando: 6.days.ago) }
    comenta('c-1', quando: 1.day.ago)
    meta_volta
    mandados.clear

    travel_to(2.days.from_now) { varrer }

    expect(mandados).to eq(['c-1'])
    expect(acoes('v-0') & acoes('v-1') & acoes('v-2')).to include('private_reply_expired')
  end

  it 'o Redis falha no fim da segunda tentativa: o botão não volta para quem já a ganhou', :aggregate_failures do
    Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: 'c-1', action: 'private_reply_failed', actor: 'ai',
                                      conversation: conversation)
    resposta_da_meta['c-1'] = Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, erro: 'meta_refused', codigo: 100, subcodigo: 33, http: 400)
    allow(described_class).to receive(:sair!).and_raise(Redis::CannotConnectError)

    entra('c-1', de_novo: true)

    expect(acoes('c-1')).to contain_exactly('private_reply_failed', 'owner_private_tried')
  end

  it 'a Meta recusa na vez e o processo morre antes de sair da fila: não chama a Meta de novo, e o dono vê um motivo só', :aggregate_failures do
    comenta('c-1')
    meta_volta
    mandados.clear
    resposta_da_meta['c-1'] = Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, erro: 'meta_refused', codigo: 100, http: 400)
    allow(Crm::MetaAds::ComentariosIa::Registro).to receive(:soltar!).and_wrap_original do |original, item, acao|
      raise 'o banco caiu' if acao == 'private_reply_waiting'

      original.call(item, acao)
    end
    varrer
    expect(acoes('c-1')).to contain_exactly('ai_seen', 'private_reply_waiting', 'private_reply_failed')

    allow(Crm::MetaAds::ComentariosIa::Registro).to receive(:soltar!).and_call_original
    travel_to(11.minutes.from_now) { varrer }

    expect(mandados).to eq(['c-1'])
    expect(acoes('c-1')).to contain_exactly('ai_seen', 'private_reply_failed')
  end

  describe 'a Meta recusa quem está no envio para todos, e o processo morre antes de a pessoa sair da fila (#4039)' do
    let(:recusa) { Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, erro: 'meta_refused', codigo: 100, subcodigo: 33, http: 400) }

    before { resposta_da_meta['c-1'] = recusa }

    # A vez até a queda, e a volta dela depois do prazo.
    def recusada_com_queda
      allow(Crm::MetaAds::ComentariosIa::Registro).to receive(:soltar!).and_wrap_original do |original, item, acao|
        raise 'o banco caiu' if acao == 'private_reply_waiting'

        original.call(item, acao)
      end
      entra('c-1', de_novo: true, para_todos: true)
      na_queda = acoes('c-1')

      allow(Crm::MetaAds::ComentariosIa::Registro).to receive(:soltar!).and_call_original
      travel_to(11.minutes.from_now) { varrer }
      na_queda
    end

    def marca = Crm::MetaAdsCommentAction.find_by!(comment_id: 'c-1', action: 'owner_private_tried').ai_reason

    it 'o primeiro envio conta uma vez: a segunda tentativa continua valendo', :aggregate_failures do
      expect(recusada_com_queda).to contain_exactly('private_reply_waiting', 'private_reply_failed')

      expect(mandados).to eq(['c-1'])
      expect(acoes('c-1')).to contain_exactly('private_reply_failed', 'owner_private_tried')
      expect(marca).to be_nil
    end

    it 'com a recusa de antes, são dois envios, também depois da queda', :aggregate_failures do
      Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: 'c-1', action: 'private_reply_failed', actor: 'ai',
                                        conversation: conversation)
      recusada_com_queda

      expect(mandados).to eq(['c-1'])
      expect(acoes('c-1')).to contain_exactly('private_reply_failed', 'owner_private_tried')
      expect(marca).to eq(Crm::MetaAds::ComentariosIa::MarcaDoPedido::DE_NOVO)
    end
  end

  describe 'marcada como próxima do dono depois do toque, enquanto esperava a vez (#4039)' do
    before do
      account.enable_features!('contato_relacao', 'agente_sabe_quem_fala')
      create(:contact_inbox, contact: create(:contact, account: account), inbox: inbox, source_id: 'pessoa-c-1')
      allow(Crm::MetaAds::ComentariosIa::AssuntoPessoal).to receive(:new)
    end

    def pediu_e_marcou(**)
      described_class.fechar!(inbox.id)
      entra('c-1', de_novo: true, **)
      ContactInbox.find_by!(source_id: 'pessoa-c-1').contact.update!(relacao: :proxima)
      meta_volta
      varrer
    end

    it 'no envio para todos, fica com o dono, sem receber nem gastar IA, e livre para o botão do cartão', :aggregate_failures do
      pediu_e_marcou(para_todos: true)

      expect(mandados).to be_empty
      ficou = Crm::MetaAdsCommentAction.find_by!(comment_id: 'c-1', action: 'kept_for_owner')
      expect(ficou.ai_reason).to eq(Crm::MetaAds::ComentariosIa::Registro::PROXIMA_NA_FILA)
      expect(Crm::MetaAdsCommentPerson.count).to eq(0)
      expect(Crm::MetaAds::ComentariosIa::AssuntoPessoal).not_to have_received(:new)
    end

    it 'pelo botão do cartão, o dono decidiu por ela: recebe' do
      pediu_e_marcou

      expect(mandados).to eq(['c-1'])
    end
  end

  it 'com o Redis de pé, a fila não é refeita a cada varredura' do
    comenta('c-1')
    allow(Crm::MetaAds::ComentariosIa::Registro).to receive(:lugares_da_espera).and_call_original

    2.times { varrer }

    expect(Crm::MetaAds::ComentariosIa::Registro).to have_received(:lugares_da_espera).once
  end

  it 'o mesmo cuidado em duas redes, pausado: cada caixa guarda a sua gente', :aggregate_failures do
    outra = create(:inbox, account: account)
    comenta('c-1', quando: 2.minutes.ago)
    described_class.fechar!(outra.id)
    described_class.entrar!(comentario('f-1').tap { |item| item.inbox_id = outra.id }, care: care, decisao: 'private')
    care.update!(status: 'paused')
    [inbox, outra].each { |caixa| meta_volta(caixa) }
    varrer
    mandados.clear
    care.update!(status: 'on')

    varrer

    expect(mandados).to match_array(%w[c-1 f-1])
  end

  it 'o limite volta no meio da fila: quem falta continua esperando, e a fila para até a pausa acabar', :aggregate_failures do
    comenta('c-1', quando: 3.minutes.ago)
    comenta('c-2', quando: 2.minutes.ago)
    comenta('c-3', quando: 1.minute.ago)
    meta_volta
    resposta_da_meta['c-2'] = no_limite
    resposta_da_meta['c-3'] = no_limite
    mandados.clear

    varrer
    chamados = mandados.dup
    varrer

    expect(chamados.first).to eq('c-1')
    expect(mandados).to eq(chamados)
    expect(acoes('c-2')).to include('private_reply_waiting')
    expect(acoes('c-3')).to include('private_reply_waiting')
  end

  it 'ninguém recebe duas vezes: webhook repetido, varredura repetida e outro comentário da mesma pessoa', :aggregate_failures do
    comenta('c-1', from_id: 'ana')
    comenta('c-1', from_id: 'ana')
    comenta('c-2', from_id: 'ana')
    meta_volta
    mandados.clear

    varrer
    varrer

    expect(mandados).to eq(['c-1'])
    expect(acoes('c-2')).to include('private_reply_already')
  end

  describe 'um privado que já chamou a Meta e não teve resposta' do
    before do
      comenta('c-1', from_id: 'ana')
      Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: 'c-1', action: 'private_reply', actor: 'ai').attempt!
      meta_volta
      mandados.clear
    end

    it 'ainda saindo em outro processo: espera para ver, e só depois o dono confere, sem mandar de novo', :aggregate_failures do
      varrer
      expect(acoes('c-1')).to contain_exactly('ai_seen', 'private_reply', 'private_reply_waiting')

      travel_to(11.minutes.from_now) { varrer }
      expect(mandados).to be_empty
      expect(acoes('c-1')).to contain_exactly('ai_seen', 'private_reply', 'private_reply_unsure')
    end

    it 'o dono pausou e voltou: a equipe recebe a conversa com o que a pessoa escreveu', :aggregate_failures do
      care.update!(status: 'paused')
      travel_to(2.minutes.from_now) { varrer }
      expect(acoes('c-1')).to include('private_reply_waiting')
      care.update!(status: 'on')
      conversa = class_double(Crm::MetaAds::ComentariosIa::Conversa, para_voce!: conversation)
      allow(Crm::MetaAds::ComentariosIa::CuidarDaEspera).to receive(:new).and_wrap_original do |original, lugar|
        original.call(lugar, conversa: conversa)
      end

      travel_to(2.minutes.from_now) { varrer }

      expect(conversa).to have_received(:para_voce!).with(an_object_having_attributes(text: 'Quero!'), care, 'private_reply_unsure')
      expect(acoes('c-1')).to include('private_reply_unsure')
    end

    it 'o login venceu e não dá para reler o comentário: sai da fila, e o dono confere, sem mandar de novo', :aggregate_failures do
      sem_login = instance_double(Crm::MetaAds::ComentariosIa::Rede::Instagram)
      allow(sem_login).to receive(:ler).and_raise(Crm::MetaAds::ComentariosIa::Rede::Indisponivel)
      allow(Crm::MetaAds::ComentariosIa::Rede).to receive(:para).and_return(sem_login)

      travel_to(2.minutes.from_now) { varrer }

      expect(mandados).to be_empty
      expect(acoes('c-1')).to contain_exactly('ai_seen', 'private_reply', 'private_reply_unsure')
    end

    it 'a equipe respondeu no meio: sai da fila, e a pessoa continua reservada, porque pode já ter recebido' do
      Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: 'c-1', action: 'reply', actor: 'user',
                                        user: create(:user, account: account))

      varrer

      expect(Crm::MetaAdsCommentPerson.pluck(:comment_id)).to eq(['c-1'])
    end
  end

  describe 'a equipe mandou o privado à mão enquanto a pessoa esperava' do
    let(:atendente) { create(:user, account: account) }

    before do
      comenta('c-1', from_id: 'ana')
      privado = Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: 'c-1', action: 'private_reply',
                                                  actor: 'user', user: atendente)
      privado.attempt!
      privado.confirm!
      meta_volta
      mandados.clear
    end

    it 'sai da fila sem mandar outro, e outro comentário da pessoa também não recebe', :aggregate_failures do
      varrer
      comenta('c-2', from_id: 'ana')

      expect(mandados).to be_empty
      expect(acoes('c-1')).to contain_exactly('ai_seen', 'private_reply')
      expect(acoes('c-2')).to include('private_reply_already')
    end

    it 'e também respondeu em público: a pessoa continua reservada', :aggregate_failures do
      Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: 'c-1', action: 'reply', actor: 'user', user: atendente)

      varrer
      comenta('c-2', from_id: 'ana')

      expect(mandados).to be_empty
      expect(acoes('c-2')).to include('private_reply_already')
    end
  end

  it 'a fila do Sidekiq atrasou e há dois jobs do mesmo comentário: só um cuida dele', :aggregate_failures do
    comenta('c-1')
    meta_volta
    mandados.clear
    allow(Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob).to receive(:perform_later)
    described_class.chamar(inbox.id)

    expect(described_class.comecar!(inbox.id, 'c-1')).to be(true)
    expect { Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob.perform_now(inbox.id, 'c-1') }.not_to(change { mandados })

    described_class.terminou!(inbox.id, 'c-1')
    expect(described_class.comecar!(inbox.id, 'c-1')).to be(false)
  end

  it 'o Redis falha bem quando o comentário ia para depois: ele continua na vez, e volta para a fila no prazo', :aggregate_failures do
    comenta('c-1')
    meta_volta
    mandados.clear
    allow(Crm::MetaAds::ComentariosIa::CuidarDaEspera).to receive(:new).and_raise('defeito')
    allow(described_class).to receive(:adiar!).and_raise(Redis::CannotConnectError)
    allow(Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob).to receive(:perform_later)
    described_class.chamar(inbox.id)
    expect { Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob.perform_now(inbox.id, 'c-1') }.to raise_error(Redis::CannotConnectError)

    allow(Crm::MetaAds::ComentariosIa::CuidarDaEspera).to receive(:new).and_call_original
    allow(Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob).to receive(:perform_later).and_call_original
    Redis::Alfred.delete("#{described_class::PREFIXO}::ENVIANDO::#{inbox.id}::c-1")
    travel_to(6.minutes.from_now) { varrer }

    expect(mandados).to eq(['c-1'])
  end

  it 'o job chamado não rodou no prazo: o comentário volta para a fila' do
    comenta('c-1')
    meta_volta
    mandados.clear
    allow(Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob).to receive(:perform_later)
    described_class.chamar(inbox.id)
    described_class.chamar(inbox.id)
    expect(Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob).to have_received(:perform_later).once

    travel_to(6.minutes.from_now) { described_class.chamar(inbox.id) }
    expect(Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob).to have_received(:perform_later).twice
  end

  it 'o dono desligou o privado enquanto a pessoa esperava: fica com ele, e a pessoa fica livre para outro comentário', :aggregate_failures do
    comenta('c-1')
    care.update!(modes: [Crm::MetaAdsCommentCare::NO_COMENTARIO])
    meta_volta
    mandados.clear

    varrer

    expect(mandados).to be_empty
    expect(acoes('c-1')).to contain_exactly('ai_seen', 'kept_for_owner', 'owner_private_tried')
    expect(Crm::MetaAdsCommentPerson.count).to eq(0)
    # #4039: o dono lê o motivo verdadeiro, não o de quem ficou com ele por outra razão.
    ficou = Crm::MetaAdsCommentAction.find_by!(comment_id: 'c-1', action: 'kept_for_owner')
    expect(ficou.ai_reason).to eq(Crm::MetaAds::ComentariosIa::Registro::DESLIGADO_NA_FILA)
  end

  it 'o dono desligou o privado com o pedido dele na fila (#4039): nada foi mandado, e a tentativa continua valendo', :aggregate_failures do
    care.update!(modes: [Crm::MetaAdsCommentCare::NO_COMENTARIO])

    entra('c-1', de_novo: true)

    expect(mandados).to be_empty
    marca = Crm::MetaAdsCommentAction.find_by!(comment_id: 'c-1', action: 'owner_private_tried')
    expect(marca.ai_reason).to eq(Crm::MetaAds::ComentariosIa::MarcaDoPedido::SEM_ENVIO)
  end

  it 'o mesmo com quem a Meta já tinha recusado: a recusa de antes sai da tela, mas o envio dela continua contado', :aggregate_failures do
    Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: 'c-1', action: 'private_reply_failed', actor: 'ai',
                                      conversation: conversation)
    care.update!(modes: [Crm::MetaAdsCommentCare::NO_COMENTARIO])

    entra('c-1', de_novo: true)

    expect(acoes('c-1')).to include('kept_for_owner')
    expect(acoes('c-1')).not_to include('private_reply_failed')
    marca = Crm::MetaAdsCommentAction.find_by!(comment_id: 'c-1', action: 'owner_private_tried')
    expect(marca.ai_reason).to eq(Crm::MetaAds::ComentariosIa::MarcaDoPedido::PRIMEIRA)
  end

  it 'a IA fora do ar na vez: a pessoa continua reservada, e outro comentário dela não passa na frente', :aggregate_failures do
    comenta('c-1', from_id: 'ana', quando: 2.minutes.ago)
    fora_do_ar = instance_double(Crm::MetaAds::ComentariosIa::Escrita)
    allow(fora_do_ar).to receive(:textos).and_raise(Crm::MetaAds::ComentariosIa::Classificador::Indisponivel)
    allow(Crm::MetaAds::ComentariosIa::Escrita).to receive_messages(ligada?: true, new: fora_do_ar)
    meta_volta
    varrer
    expect(Crm::MetaAdsCommentPerson.pluck(:comment_id)).to eq(['c-1'])

    allow(Crm::MetaAds::ComentariosIa::Escrita).to receive(:ligada?).and_return(false)
    mandados.clear
    comenta('c-2', from_id: 'ana')
    travel_to(11.minutes.from_now) { varrer }

    expect(mandados).to eq(['c-1'])
    expect(acoes('c-2')).to include('private_reply_already')
  end

  it 'pedido do dono sem oferta nem "para quem": sai na vez, como sairia na hora' do
    care.update!(offer: nil)
    meta_volta

    entra('c-1', de_novo: true)

    expect(mandados).to eq(['c-1'])
  end

  it 'pedido do dono, limite de novo e depois recusa: a mesma conversa serve, sem abrir outra', :aggregate_failures do
    Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: 'c-1', action: 'private_reply_failed', actor: 'ai',
                                      conversation: conversation)
    entra('c-1', de_novo: true)
    expect(acoes('c-1')).to contain_exactly('private_reply_failed', 'private_reply_waiting')

    resposta_da_meta['c-1'] = Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, erro: 'meta_refused', codigo: 100, subcodigo: 33, http: 400)
    Redis::Alfred.delete("#{described_class::PREFIXO}::FECHADA::#{inbox.id}")
    varrer

    falhas = Crm::MetaAdsCommentAction.where(comment_id: 'c-1', action: 'private_reply_failed')
    expect(falhas.pluck(:conversation_id, :meta_error_code)).to eq([[conversation.id, 100]])
    expect(account.conversations.count).to eq(1)
  end

  it 'pedido do dono e a IA não sabe escrever: vai o texto do dono, como no envio na hora', :aggregate_failures do
    nao_sabe = instance_double(Crm::MetaAds::ComentariosIa::Escrita, textos: { dono: true })
    allow(Crm::MetaAds::ComentariosIa::Escrita).to receive_messages(ligada?: true, new: nao_sabe)
    meta_volta
    entra('c-1', de_novo: true)
    entra('c-2')

    expect(mandados).to eq(['c-1'])
    expect(acoes('c-2')).to include('kept_for_owner')
  end

  it 'passaram os 7 dias na fila: não manda, conta como não recebido com o motivo, e a pessoa fica livre', :aggregate_failures do
    comenta('c-1', quando: 6.days.ago)
    meta_volta
    mandados.clear

    travel_to(2.days.from_now) { varrer }

    expect(mandados).to be_empty
    expect(acoes('c-1')).to contain_exactly('ai_seen', 'private_reply_expired')
    expect(Crm::MetaAdsCommentPerson.count).to eq(0)
  end

  # O "Esperando você" só mostra o primeiro nível: sem a conversa, ninguém saberia do pedido.
  describe 'pediu o material numa resposta, esperou a vez e não recebeu (#4039)' do
    let(:avaliacao) do
      Crm::MetaAds::ComentariosIa::Classificador::Avaliacao.new(chave: 'private', escolha: 'private', certeza: 0.9, pedido: 'material_request')
    end
    let(:conversa) { class_double(Crm::MetaAds::ComentariosIa::Conversa, para_voce!: conversation, anotar!: conversation) }
    let(:recusa) { Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, erro: 'meta_refused', codigo: 100, subcodigo: 33, http: 400) }

    def responde(comment_id, parent_id: 'c-0', quando: 1.minute.ago)
      item = comentario(comment_id, quando: quando).tap { |resposta| resposta.parent_id = parent_id }
      Crm::MetaAds::ComentariosIa::Cuidar.new(item, classificador: classificador).call
    end

    def abriu_a_conversa(comment_id, acao)
      expect(conversa).to have_received(:para_voce!)
        .with(an_object_having_attributes(comment_id: comment_id, text: 'Quero!'), care, 'material_request').once
      expect(Crm::MetaAdsCommentAction.find_by!(comment_id: comment_id, action: acao).conversation_id).to eq(conversation.id)
    end

    before do
      # A conversa nasce aqui, fora do `perform_enqueued_jobs`, como em `meta_volta`.
      dublada = conversa
      allow(Crm::MetaAds::ComentariosIa::CuidarDaEspera).to receive(:new).and_wrap_original do |original, lugar|
        original.call(lugar, conversa: dublada)
      end
    end

    it 'a Meta recusa na vez: a conversa abre, mesmo com a fila refeita do banco', :aggregate_failures do
      responde('r-1')
      limpar_a_fila
      resposta_da_meta['r-1'] = recusa

      varrer
      varrer

      abriu_a_conversa('r-1', 'kept_for_owner')
      expect(acoes('r-1')).not_to include('private_reply_waiting')
    end

    it 'o dono desligou o privado: a conversa abre, com o motivo de sempre gravado', :aggregate_failures do
      responde('r-1')
      care.update!(modes: [Crm::MetaAdsCommentCare::NO_COMENTARIO])
      meta_volta

      varrer

      abriu_a_conversa('r-1', 'kept_for_owner')
      ficou = Crm::MetaAdsCommentAction.find_by!(comment_id: 'r-1', action: 'kept_for_owner')
      expect(ficou.ai_reason).to eq(Crm::MetaAds::ComentariosIa::Registro::DESLIGADO_NA_FILA)
    end

    it 'passaram os 7 dias: a conversa abre', :aggregate_failures do
      responde('r-1', quando: 6.days.ago)
      mandados.clear

      travel_to(2.days.from_now) { varrer }

      expect(mandados).to be_empty
      abriu_a_conversa('r-1', 'private_reply_expired')
    end

    it 'no comentário de primeiro nível, que a lista mostra, e em quem recebe, nenhuma conversa a mais', :aggregate_failures do
      responde('c-1', parent_id: nil)
      responde('r-1', quando: 2.minutes.ago)
      meta_volta
      resposta_da_meta['c-1'] = recusa

      varrer

      expect(mandados.last(2)).to match_array(%w[c-1 r-1])
      expect(conversa).not_to have_received(:para_voce!).with(anything, anything, 'material_request')
    end

    # #4009: o pedido foi lido antes de o dono marcar a pessoa como próxima.
    describe 'marcada como próxima enquanto esperava (#4009)' do
      let(:assunto) { { 'assunto' => 'pessoal', 'certeza' => 0.95 } }

      before do
        account.enable_features!('contato_relacao', 'agente_sabe_quem_fala')
        create(:contact_inbox, contact: create(:contact, account: account), inbox: inbox, source_id: 'pessoa-r-1')
        pergunta = instance_double(Crm::MetaAds::ComentariosIa::AssuntoPessoal, avaliar: assunto)
        allow(Crm::MetaAds::ComentariosIa::AssuntoPessoal).to receive(:new).and_return(pergunta)
      end

      def marcada_enquanto_espera(**)
        responde('r-1', **)
        mandados.clear
        ContactInbox.find_by!(source_id: 'pessoa-r-1').contact.update!(relacao: :proxima)
      end

      def expect_sem_conversa(acao)
        expect(mandados).to be_empty
        expect(conversa).not_to have_received(:para_voce!)
        expect(Crm::MetaAdsCommentAction.find_by!(comment_id: 'r-1', action: acao)).to have_attributes(conversation_id: nil, ai_reason: nil)
        expect(described_class.caixas).to be_empty
      end

      it 'o recado pessoal fica com o dono, sem a conversa do pedido', :aggregate_failures do
        marcada_enquanto_espera
        meta_volta

        varrer

        expect_sem_conversa('kept_for_owner')
      end

      it 'com o privado desligado, o recado também não vira pedido que esperava a vez', :aggregate_failures do
        marcada_enquanto_espera
        care.update!(modes: [Crm::MetaAdsCommentCare::NO_COMENTARIO])
        meta_volta

        varrer

        expect_sem_conversa('kept_for_owner')
      end

      it 'passados os 7 dias, fica só o motivo', :aggregate_failures do
        marcada_enquanto_espera(quando: 6.days.ago)

        travel_to(2.days.from_now) { varrer }

        expect_sem_conversa('private_reply_expired')
      end

      context 'when the comment is about the company' do
        let(:assunto) { { 'assunto' => 'empresa', 'certeza' => 0.95 } }

        it 'recusado pela Meta, o pedido dela abre a conversa, como o de qualquer cliente', :aggregate_failures do
          marcada_enquanto_espera
          meta_volta
          resposta_da_meta['r-1'] = recusa

          varrer

          expect(mandados).to eq(['r-1'])
          abriu_a_conversa('r-1', 'kept_for_owner')
        end
      end
    end
  end

  it 'a equipe já respondeu enquanto a pessoa esperava: sai da fila sem mandar' do
    comenta('c-1')
    Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: 'c-1', action: 'reply', actor: 'user',
                                      user: create(:user, account: account))
    meta_volta
    mandados.clear

    varrer

    expect(mandados).to be_empty
    expect(described_class.caixas).to be_empty
  end

  it 'cuidado pausado: a pessoa continua na fila, e quem é de outro post passa', :aggregate_failures do
    outro = create(:crm_meta_ads_comment_care, account: account, target_id: '1791')
    comenta('c-1', quando: 2.minutes.ago)
    described_class.entrar!(comentario('d-1').tap { |item| item.post_id = '1791' }, care: outro, decisao: 'private')
    care.update!(status: 'paused')
    meta_volta
    mandados.clear

    varrer

    expect(mandados).to eq(['d-1'])
    expect(acoes('c-1')).to include('private_reply_waiting')
    # Quem está parado não segura quem chega.
    expect(described_class.gente_na_vez?(inbox.id)).to be(false)

    care.update!(status: 'on')
    varrer
    expect(mandados).to eq(%w[d-1 c-1])
  end

  it 'os 7 dias passam com o cuidado pausado: o dono vê o porquê, sem precisar voltar a cuidar' do
    comenta('c-1', quando: 6.days.ago)
    care.update!(status: 'paused')
    meta_volta
    varrer
    expect(acoes('c-1')).to include('private_reply_waiting')

    travel_to(2.days.from_now) { varrer }

    expect(acoes('c-1')).to contain_exactly('ai_seen', 'private_reply_expired')
  end

  it 'um defeito num comentário não prende os de trás' do
    comenta('c-1', quando: 2.minutes.ago)
    comenta('c-2')
    meta_volta
    mandados.clear
    allow(Crm::MetaAds::ComentariosIa::CuidarDaEspera).to receive(:new).and_wrap_original do |original, lugar|
      raise 'defeito' if lugar.comentario.comment_id == 'c-1'

      original.call(lugar)
    end

    varrer

    expect(mandados).to eq(['c-2'])
    expect(acoes('c-1')).to include('private_reply_waiting')
  end

  it 'só ids no Redis e na linha de espera: nem o texto nem o nome de quem comentou', :aggregate_failures do
    comenta('c-1')

    no_redis = Redis::Alfred.with { |conn| conn.hvals("#{described_class::PREFIXO}::LUGARES::#{inbox.id}") }
    no_banco = Crm::MetaAdsCommentAction.where(action: 'private_reply_waiting').pluck(:ai_reason)

    expect(no_redis).to eq(no_banco)
    expect(no_banco.first).to include('c-1')
    expect(no_banco.first).not_to include('Quero!')
    expect(no_banco.first).not_to include('from_name')
  end

  it 'o resultado do "Tentar de novo" só começa a vencer quando não falta mais ninguém', :aggregate_failures do
    prazo = -> { Redis::Alfred.ttl("#{described_class::PREFIXO}::PEDIDO::#{care.id}") }
    described_class.fechar!(inbox.id)
    described_class.entrar_todos!([comentario('c-1'), comentario('c-2')], care: care, decisao: 'private', de_novo: true)

    described_class.sair!(inbox.id, 'c-1')
    described_class.pedido_andou!(care.id)
    expect(prazo.call).to be > described_class::RESULTADO.to_i

    described_class.sair!(inbox.id, 'c-2')
    described_class.pedido_andou!(care.id)
    expect(prazo.call).to be <= described_class::RESULTADO.to_i
  end

  it 'o Redis se perde com parte do pedido já aceita: a tela não dá um total, nem agora nem quando acabar', :aggregate_failures do
    described_class.fechar!(inbox.id)
    described_class.entrar_todos!([comentario('c-1', quando: 2.minutes.ago), comentario('c-2')], care: care, decisao: 'private', de_novo: true)
    resposta_da_meta['c-1'] = aceito
    Redis::Alfred.delete("#{described_class::PREFIXO}::FECHADA::#{inbox.id}")
    varrer
    expect(described_class.do_cuidado(care, [inbox.id])).to include(retrying: ['c-2'], total_unknown: false)

    limpar_a_fila
    described_class.fechar!(inbox.id)
    varrer
    expect(described_class.do_cuidado(care, [inbox.id])).to include(retrying: ['c-2'], total_unknown: true)
    # Outro pedido no meio não começa uma lista pela metade.
    described_class.entrar_todos!([comentario('c-3')], care: care, decisao: 'private', de_novo: true)
    expect(described_class.do_cuidado(care, [inbox.id])).to include(retrying: match_array(%w[c-2 c-3]), total_unknown: true)

    meta_volta
    varrer
    expect(described_class.do_cuidado(care, [inbox.id])).to include(retrying: [], retried: 0, asked: [], total_unknown: false)
  end

  it 'muita gente de uma vez: uma gravação no banco, uma chamada por caixa, e quem já espera não entra de novo', :aggregate_failures do
    described_class.fechar!(inbox.id)
    described_class.entrar!(comentario('c-1'), care: care, decisao: 'private')
    allow(described_class).to receive(:chamar)
    allow(Crm::MetaAdsCommentAction).to receive(:insert_all!).and_call_original

    described_class.entrar_todos!(%w[c-1 c-2 c-3].map { |id| comentario(id) }, care: care, decisao: 'private', de_novo: true)

    expect(Crm::MetaAdsCommentAction).to have_received(:insert_all!).once
    expect(described_class).to have_received(:chamar).with(inbox.id).once
    expect(Crm::MetaAdsCommentAction.where(action: 'private_reply_waiting').group(:comment_id).count).to eq('c-1' => 1, 'c-2' => 1, 'c-3' => 1)
    expect(described_class.do_cuidado(care, [inbox.id])).to include(waiting: 1, retrying: match_array(%w[c-2 c-3]))
  end

  it 'dois pedidos juntos, um deles a primeira vez (#4039): a tela não diz "de novo" para quem nunca recebeu', :aggregate_failures do
    primeira = -> { described_class.do_cuidado(care, [inbox.id])[:first_send] }
    pedir = lambda do |id, **opcoes|
      described_class.entrar_todos!([comentario(id)], care: care, decisao: 'private', de_novo: true, **opcoes)
    end
    described_class.fechar!(inbox.id)

    pedir.call('c-1')
    expect(primeira.call).to be(false)
    pedir.call('c-2', primeira: true)
    expect(primeira.call).to be(true)
    pedir.call('c-3')
    expect(primeira.call).to be(true)

    %w[c-1 c-2 c-3].each { |id| described_class.sair!(inbox.id, id) }
    pedir.call('c-4')
    expect(primeira.call).to be(false)
  end

  describe '.do_cuidado (a tela)' do
    it 'conta quem espera neste post, e as horas pelo rodízio com o outro post da caixa', :aggregate_failures do
      outro = create(:crm_meta_ads_comment_care, account: account, target_id: '1791')
      comenta('c-1')
      %w[d-1 d-2].each { |id| described_class.entrar!(comentario(id), care: outro, decisao: 'private') }
      # Um por hora: a vez de c-1 chega, no máximo, depois de uma volta dos dois posts.
      stub_const("#{described_class}::POR_MINUTO", 1 / 60.0)

      expect(described_class.do_cuidado(care, [inbox.id]))
        .to eq(waiting: 1, retrying: [], hours: 2, retried: 0, asked: [], total_unknown: false, first_send: false)
    end
  end
end
