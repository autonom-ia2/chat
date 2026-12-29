require 'rails_helper'

# #4082 — "leia todas as conversas perdidas deste mês e me diga por que perdemos".
RSpec.describe Autonomia::Guide::Revisoes::Vendas do
  let(:conta_e_admin) { create_account_and_user }
  let(:account) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:caixa) { create(:inbox, account: account) }
  let(:funil) { create_crm_pipeline(account: account, user: admin, name: 'Vendas').first }
  let(:mes) { { 'de' => '2026-12-01', 'ate' => '2026-12-31' } }
  let(:contexto) { Autonomia::Guide::Contexto.new(account: account, user: admin) }

  around { |exemplo| with_modified_env(CRM_KANBAN_ENABLED: 'true') { exemplo.run } }

  before do
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, configured?: true))
  end

  # A conversa começou meses antes: o que vale é o dia em que a venda fechou.
  def conversa = create(:conversation, account: account, inbox: caixa, created_at: Time.zone.parse('2026-08-01 10:00'))

  def venda(desfecho, fechou_em, da_conversa: nil, motivo: nil)
    account.crm_cards.create!(title: 'Venda', pipeline: funil, stage: funil.stages.first, contact: da_conversa&.contact,
                              primary_conversation: da_conversa, inbox: da_conversa&.inbox)
           .tap { |card| card.update!(status: desfecho, lost_reason: motivo) && card.update!(closed_at: Time.zone.parse(fechou_em)) }
  end

  def ids(params, quem: admin) = Autonomia::Guide::Revisoes::Selecao.new(account: account, user: quem, params: params).ids

  def chamar(params)
    Autonomia::Agents::Tools::Native::GuiaRevisarConversas.new(agent: nil, operador: contexto, params: params).call
  end

  it 'escolhe as conversas das vendas perdidas no período, e só elas', :aggregate_failures do
    perdida, ganha, antiga = Array.new(3) { conversa }
    venda('lost', '2026-12-10 10:00', da_conversa: perdida)
    venda('won', '2026-12-10 10:00', da_conversa: ganha)
    venda('lost', '2026-11-10 10:00', da_conversa: antiga)

    expect(ids(mes.merge('vendas' => 'perdida'))).to eq([perdida.id])
    expect(ids(mes.merge('vendas' => 'ganha'))).to eq([ganha.id])
  end

  it 'conta a venda arquivada depois de perdida e a conversa ligada ao card', :aggregate_failures do
    principal, ligada = Array.new(2) { conversa }
    card = venda('lost', '2026-12-10 10:00', da_conversa: principal)
    card.update!(status: :archived)
    Crm::CardConversation.find_or_create_by!(account: account, card: card, conversation: ligada)

    expect(ids(mes.merge('vendas' => 'perdida'))).to contain_exactly(principal.id, ligada.id)
  end

  it 'quem não vê a caixa não lê a conversa da venda' do
    venda('lost', '2026-12-10 10:00', da_conversa: conversa)

    expect(ids(mes.merge('vendas' => 'perdida'), quem: create(:user, account: account, role: :agent))).to eq([])
  end

  it 'a pessoa pede, o Guia lê todas, diz a conta que fecha com o funil e depois responde os motivos', :aggregate_failures do
    lidas = Array.new(2) { conversa }
    lidas.each { |uma| venda('lost', '2026-12-10 10:00', da_conversa: uma) }
    venda('lost', '2026-12-11 10:00')

    expect(chamar(mes.merge('vendas' => 'perdida', 'titulo' => 'Vendas perdidas'))).to include('Achei 2 conversas de 3 vendas; 1 sem conversa')

    revisao = Autonomia::Guide::Revisao.last
    revisao.update!(status: 'concluida', posicao: 2, lidas: 2, resultados: lidas.map do |uma|
      { 'categoria' => 'Preço', 'motivo' => 'Achou caro', 'conversa_id' => uma.id, 'numero' => uma.display_id, 'trecho' => 'Está caro',
        'mensagem' => 77, 'disse' => 'cliente' }
    end)
    expect(Autonomia::Guide::Revisoes::Aviso.bloco(account, admin)).to include('PRONTA', 'acao ler')
    lido = JSON.parse(chamar({ 'acao' => 'ler' }))

    expect(lido['motivos']).to eq([{ 'motivo' => 'Preço', 'quantas' => 2 }])
    expect(lido['conversas'].pluck('conversation_id')).to match_array(lidas.map(&:display_id))
    expect(lido['conversas']).to all(include('trecho' => 'Está caro', 'quem_disse' => 'cliente', 'cliente' => end_with('?messageId=77)')))
    expect(contexto.leu?(lidas.first.display_id, %w[conversation_id])).to be(true)
  end

  it 'a IA recebe o motivo que a equipe registrou no card', :aggregate_failures do
    uma = conversa
    create(:message, conversation: uma, account: account, inbox: caixa, message_type: :incoming, content: 'Ficou caro')
    venda('lost', '2026-12-10 10:00', da_conversa: uma, motivo: 'Sumiu')
    chamar(mes.merge('vendas' => 'perdida'))
    cliente = instance_double(Crm::Ai::ResponsesClient)
    allow(cliente).to receive(:create).and_return({ text: { categoria: 'Preço', motivo: 'Achou caro' }.to_json, usage: {} })
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'chave-de-teste' }))

    Autonomia::Guide::Revisoes::Revisor.new(Autonomia::Guide::Revisao.last).revisar(uma)

    expect(cliente).to have_received(:create) do |input:, **|
      expect(JSON.parse(input)['vendas']).to match([a_hash_including('funil' => 'Vendas', 'motivo_registrado' => 'Sumiu')])
    end
  end

  it 'a venda fechada à noite sai com o dia da conta, não o de Londres' do
    account.update!(reporting_timezone: 'America/Sao_Paulo')
    uma = conversa
    venda('lost', '2027-01-01 01:00', da_conversa: uma)
    vendas = Autonomia::Guide::Revisoes::Selecao.new(account: account, user: admin, params: mes.merge('vendas' => 'perdida')).vendas

    expect(vendas.da(uma)).to match([a_hash_including(fechou_em: '2026-12-31')])
  end

  it 'sem período, a venda antiga que não guardou quando fechou não derruba a leitura', :aggregate_failures do
    lida = conversa
    venda('lost', '2026-12-10 10:00', da_conversa: lida, motivo: 'Preço')
    account.crm_cards.last.update_columns(closed_at: nil) # rubocop:disable Rails/SkipsModelValidations
    vendas = described_class.new(account: account, user: admin, desfecho: 'perdida', periodo: nil...nil)

    expect(vendas.da(lida).size).to eq(1)
    expect(vendas.da(lida).first).to include(motivo_registrado: 'Preço')
    expect(vendas.da(lida).first).not_to have_key(:fechou_em)
  end

  it 'recusa um desfecho que não existe' do
    expect(chamar(mes.merge('vendas' => 'talvez'))).to include('perdida, ganha')
  end
end
