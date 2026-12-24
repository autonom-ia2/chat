require 'rails_helper'

# #4010: "Começar a vender", tudo ou nada.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::Comecar do
  include_context 'with a venda na conversa'

  let(:erro) { Crm::MetaAds::ComentariosIa::Painel::Error }
  let(:agentes) { Autonomia::Agents::Agent.where(account: account) }
  let(:texto) { 'Mentoria por R$ 497' }
  let(:nasce_a_ana) { { acao: 'cria', nome: 'Ana' } }
  let!(:care) { create(:crm_meta_ads_comment_care, account: account, inbox: inbox) }

  before do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    stub_request(:post, 'https://api.openai.com/v1/responses').to_return(
      status: 200, headers: { 'Content-Type' => 'application/json' },
      body: { id: 'resp_1', output_text: { prices: ['R$ 497'], links: [] }.to_json, usage: { input_tokens: 90, output_tokens: 9 } }.to_json
    )
  end

  def painel(alvo = { 'kind' => 'post', 'post_id' => care.target_id, 'networks' => ['instagram'], 'inbox_id' => inbox.id })
    fonte = instance_double(Crm::MetaAds::ComentariosIa::Fonte, redes: { 'instagram' => { inbox_id: inbox.id, post_id: care.target_id } })
    Crm::MetaAds::ComentariosIa::Painel.new(account: account, alvo: alvo, fonte: fonte, conversation_access: ->(_) { true }, viewer: user)
  end

  def comecar(mostrado: nasce_a_ana, sells_text: texto, quem: dona, no_painel: painel, &)
    described_class.new(painel: no_painel, account_user: quem).call(sells_text: sells_text, mostrado: mostrado, &)
  end

  def nada_foi_feito
    expect(care.reload).to have_attributes(selling_since: nil, sells_text: nil)
    expect(Autonomia::Agents::AgentInbox.where(inbox: inbox)).to be_empty
  end

  it 'Direct sem ninguém: cria a atendente que a tela anunciou, liga e guarda a venda', :aggregate_failures do
    resultado = comecar

    ana = resultado.agente.reload
    expect(resultado).to have_attributes(criou: true, broken_link: false)
    expect(ana).to have_attributes(name: 'Ana', status: 'active', enabled: true, agent_type: 'custom', created_by: user)
    expect(Autonomia::Agents::QuemResponde.porta_da_caixa(inbox).agent).to eq(ana)
    expect(ana.instruction_versions.count).to eq(1)
    expect(care.reload).to have_attributes(sells_text: texto, sells_excerpts: [{ 'kind' => 'price', 'text' => 'R$ 497' }],
                                           selling_since: be_present, inbox_id: inbox.id)
  end

  it 'a instrução de nascença não tem produto, preço nem link, e a marca é a impressão dela', :aggregate_failures do
    ana = comecar.agente

    expect(ana.instruction).to start_with('Você atende quem escreve no Direct')
    %w[Mentoria 497 http].each { |do_post| expect(ana.instruction).not_to include(do_post) }
    expect(ana.config['venda']).to eq(Digest::SHA256.hexdigest(ana.instruction))
  end

  it 'a atendente que já responde é usada, mesmo que a tela mostrasse outra coisa', :aggregate_failures do
    clara = na_porta(agente('Clara'))

    expect(comecar).to have_attributes(agente: clara, criou: false)
    expect(agentes.count).to eq(1)
    expect(clara.reload.config).not_to have_key('venda')
  end

  it 'o único que serve entra no Direct, e a parada volta', :aggregate_failures do
    clara = agente('Clara')
    expect(comecar(mostrado: { 'acao' => 'poe', 'nome' => 'Clara' })).to have_attributes(agente: clara, criou: false)

    clara.reload.update!(status: :paused, enabled: false)
    comecar(mostrado: { acao: 'poe', nome: 'Clara' })
    expect(clara.reload).to be_operating
    expect(agentes.count).to eq(1)
  end

  it 'mudou depois que a tela mostrou: nada é feito', :aggregate_failures do
    agente('Clara')

    expect { comecar }.to raise_error(erro, 'attendant_changed')
    nada_foi_feito
  end

  it 'dois toques com a mesma tela criam uma só' do
    expect([comecar, comecar].map(&:criou)).to eq([true, false])
    expect(agentes.count).to eq(1)
  end

  it 'o toque que leu o cuidado antes do outro grava o texto dele inteiro, e a data do primeiro fica', :aggregate_failures do
    care.update!(sells_text: texto)
    atrasado = painel
    atrasado.cuidado
    comecar(sells_text: 'Curso novo')
    desde = care.reload.selling_since

    travel_to(1.minute.from_now) { comecar(no_painel: atrasado) }

    expect(care.reload).to have_attributes(sells_text: texto, sells_excerpts: [{ 'kind' => 'price', 'text' => 'R$ 497' }], selling_since: desde)
  end

  it 'a porta ocupada no meio: tenta uma vez mais, sem deixar a primeira para trás', :aggregate_failures do
    ocupada = Autonomia::Agents::Operate::InboxConnector::Result.new(status: :error, error: :inbox_already_connected)
    conector = instance_double(Autonomia::Agents::Operate::InboxConnector, perform: ocupada)
    vezes = 0
    allow(Autonomia::Agents::Operate::InboxConnector).to receive(:new).and_wrap_original do |original, **args|
      (vezes += 1) == 1 ? conector : original.call(**args)
    end

    expect(comecar.criou).to be(true)
    expect(agentes.count).to eq(1)
  end

  it 'o conector recusa: nem agente, nem vínculo, nem venda', :aggregate_failures do
    recusa = Autonomia::Agents::Operate::InboxConnector::Result.new(status: :error, error: :agent_not_active)
    allow(Autonomia::Agents::Operate::InboxConnector).to receive(:new)
      .and_return(instance_double(Autonomia::Agents::Operate::InboxConnector, perform: recusa))

    expect { comecar }.to raise_error(erro, 'attendant_not_connected')
    expect(agentes.count).to eq(0)
    nada_foi_feito
  end

  it 'mudar o texto mantém a data; parar guarda o texto e deixa a atendente no Direct', :aggregate_failures do
    ana = comecar.agente
    desde = care.reload.selling_since

    travel_to(1.day.from_now) { comecar(sells_text: 'Mentoria por R$ 497, com bônus') }
    expect(care.reload).to have_attributes(selling_since: desde, sells_text: 'Mentoria por R$ 497, com bônus')

    described_class.parar!(painel)
    expect(care.reload).to have_attributes(selling_since: nil, sells_text: 'Mentoria por R$ 497, com bônus')
    expect(Autonomia::Agents::QuemResponde.porta_da_caixa(inbox).agent).to eq(ana)
  end

  it 'parar lê o cuidado de novo: o que nasceu enquanto ela parava também para', :aggregate_failures do
    care.destroy!
    de_quem_para = painel
    expect(de_quem_para.cuidado).to be_nil
    expect { described_class.parar!(de_quem_para) }.to raise_error(erro, 'not_on')
    expect { described_class.parar!(de_quem_para, desistindo: true) }.not_to raise_error

    nasceu = create(:crm_meta_ads_comment_care, account: account, inbox: inbox, target_id: care.target_id, sells_text: texto,
                                                selling_since: Time.current)
    described_class.parar!(de_quem_para, desistindo: true)
    expect(nasceu.reload.selling_since).to be_nil
  end

  describe 'quem pode' do
    let(:pessoa) { create(:user, account: account, role: :agent).account_users.find_by(account: account) }

    it 'quem não alcança a caixa, ou não mexe em agentes, não cria ninguém', :aggregate_failures do
      expect { comecar(quem: pessoa) }.to raise_error(erro, 'not_inbox_member')

      create(:inbox_member, inbox: inbox, user: pessoa.user)
      expect { comecar(quem: pessoa.reload) }.to raise_error(erro, 'agent_not_allowed')
      expect(agentes.count).to eq(0)
      nada_foi_feito
      expect(a_request(:post, 'https://api.openai.com/v1/responses')).not_to have_been_made
    end

    it 'com a atendente já no Direct, basta alcançar a caixa' do
      na_porta(agente('Clara'))
      create(:inbox_member, inbox: inbox, user: pessoa.user)

      expect(comecar(quem: pessoa.reload).criou).to be(false)
    end
  end

  describe 'o que recusa' do
    it 'robô de fora, texto vazio ou longo, chave desligada e cuidado pausado', :aggregate_failures do
      expect { comecar(sells_text: ' ') }.to raise_error(erro, 'invalid_sells_text')
      expect { comecar(sells_text: 'a' * 2_001) }.to raise_error(erro, 'invalid_sells_text')

      care.update!(status: 'paused')
      expect { comecar }.to raise_error(erro, 'not_on')
      care.update!(status: 'on')

      robo = AgentBotInbox.create!(inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account, outgoing_url: 'https://robo.example'))
      expect { comecar }.to raise_error(erro, 'outside_bot')
      robo.destroy!

      account.disable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG)
      expect { comecar }.to raise_error(erro, 'sale_unavailable')
      nada_foi_feito
    end
  end

  it 'liga o cuidado e a venda no mesmo toque; a venda falhou, o cuidado não fica ligado', :aggregate_failures do
    care.update!(status: 'paused')
    no_painel = painel
    ligar = -> { no_painel.cuidado.update!(status: 'on') }

    expect { comecar(no_painel: no_painel, mostrado: { acao: 'cria', nome: 'Clara' }, &ligar) }.to raise_error(erro, 'attendant_changed')
    expect(care.reload.status).to eq('paused')

    no_painel = painel
    comecar(no_painel: no_painel) { no_painel.cuidado.update!(status: 'on') }
    expect(care.reload).to have_attributes(status: 'on', selling_since: be_present)
  end

  it 'no anúncio, o cuidado passa a guardar a caixa, e salvar de novo não a apaga', :aggregate_failures do
    anuncio = create(:crm_meta_ads_comment_care, account: account, target_kind: 'ad', target_id: '6100', inbox: nil)
    do_anuncio = painel({ 'kind' => 'ad', 'ad_id' => '6100', 'networks' => ['instagram'], 'post_ids' => ['1790'] })

    comecar(no_painel: do_anuncio)
    expect(anuncio.reload.inbox_id).to eq(inbox.id)

    do_anuncio.salvar!(message: 'Oi!', para_quem: 'quem pedir', phrases: anuncio.phrases, status: 'on', user: user)
    expect(anuncio.reload.inbox_id).to eq(inbox.id)
  end

  it 'apagar a caixa para a venda do anúncio, mas não apaga o cuidado dele', :aggregate_failures do
    anuncio = create(:crm_meta_ads_comment_care, account: account, target_kind: 'ad', target_id: '6100', inbox: inbox, network: 'both',
                                                 sells_text: texto, selling_since: 1.day.ago)

    inbox.destroy!

    expect(anuncio.reload).to have_attributes(inbox_id: nil, selling_since: nil, status: 'on')
    expect(Crm::MetaAdsCommentCare.exists?(care.id)).to be(false)
  end
end
