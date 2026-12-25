require 'rails_helper'

# O total que o Guia diz é o do recorte que a pessoa pediu (#4082, termo 1.2).
RSpec.describe Autonomia::Guide::TotalDaLeitura do
  # Contra a aplicação de verdade: rota, permissão, contagem e página. A página tem 2 itens para nenhum total sair do
  # tamanho dela por acaso.
  describe 'as conversas, pela mesma leitura que o Guia faz' do
    let(:conta) { create(:account) }
    let(:pessoa) { create(:user, account: conta, role: :administrator) }
    let(:colega) { create(:user, account: conta, role: :agent) }
    let(:loja) { create(:inbox, account: conta) }
    let(:site) { create(:inbox, account: conta) }
    let(:time) { create(:team, account: conta, allow_auto_assign: false) }
    let(:consulta) { Autonomia::Guide::Consulta.new(account: conta, user: pessoa) }

    before do
      [loja, site].each { |caixa| [pessoa, colega].each { |quem| create(:inbox_member, inbox: caixa, user: quem) } }
      # Fora do time, o responsável cairia ao gravar (`AssignmentHandler`).
      create(:team_member, team: time, user: pessoa)
      conversa(loja, team: time)
      conversa(loja)
      conversa(site)
      conversa(loja, assignee: pessoa, team: time)
      conversa(loja, assignee: pessoa)
      conversa(site, assignee: colega)
      4.times { conversa(loja, status: :resolved) }
      conversa(site, assignee: pessoa, status: :resolved)
    end

    def conversa(caixa, **)
      create(:conversation, account: conta, inbox: caixa, **)
    end

    def ler(filtros)
      with_modified_env(CONVERSATION_RESULTS_PER_PAGE: '2') { consulta.ler('conversations', filtros) }
    end

    it 'dá o número certo em 10 combinações de filtro', :aggregate_failures do
      { {} => 6,
        { assignee_type: 'unassigned' } => 3,
        { assignee_type: 'me' } => 2,
        { assignee_type: 'assigned' } => 3,
        { assignee_type: 'unassigned', status: 'resolved' } => 4,
        { assignee_type: 'unassigned', status: 'all' } => 7,
        { assignee_type: 'me', status: 'all' } => 3,
        { assignee_type: 'unassigned', inbox_id: loja.id } => 2,
        { assignee_type: 'assigned', inbox_id: site.id } => 1,
        { assignee_type: 'unassigned', team_id: time.id } => 1 }.each do |filtros, total|
        expect(ler(filtros)).to include("são #{total} no total, com os filtros desta leitura"), "filtros #{filtros}"
      end
    end

    it 'com "mudou há pouco", o total é o da lista, que vem sem página' do
      expect(ler(assignee_type: 'unassigned', updated_within: 3_600)).to include('são 3 no total')
    end
  end

  def valor(meta, filtros = {})
    described_class.new({ 'data' => { 'meta' => meta, 'payload' => [] } }, filtros: filtros, vieram: 2).valor
  end

  it 'nos artigos, o total segue a situação pedida, pelo nome ou pelo número', :aggregate_failures do
    meta = { 'articles_count' => 9, 'published_count' => 5, 'draft_articles_count' => 3, 'archived_articles_count' => 1 }

    expect(valor(meta)).to eq(9)
    expect(valor(meta, status: 'published')).to eq(5)
    expect(valor(meta, status: 0)).to eq(3)
    expect(valor(meta, 'status' => 'archived')).to eq(1)
  end

  it 'com texto procurado nas conversas, não chama de total o tamanho da página' do
    expect(valor({ 'all_count' => 25, 'unassigned_count' => 25 }, q: 'boleto')).to be_nil
  end

  it 'o zero do filtro é zero, e não o total geral' do
    expect(valor({ 'all_count' => 40, 'mine_count' => 0 }, assignee_type: 'me')).to eq(0)
  end

  it 'na busca de contatos, a página cheia não vira total: o Guia ouve que existem mais', :aggregate_failures do
    corpo = { meta: { count: 15, has_more: true }, payload: [{ id: 1, name: 'Ana' }] }.to_json
    texto = Autonomia::Guide::Resumo.new(corpo: corpo).texto

    expect(texto).to include('existem mais', 'não informou o total')
    expect(texto).not_to include('15 no total')
  end

  it 'a última parte de uma página não é a última página, e o Guia ouve isso', :aggregate_failures do
    pessoas = Array.new(20) { |n| { id: n, about: 'x' * 400 } }
    ler = lambda do |meta|
      Autonomia::Guide::Resumo.new(corpo: { meta: meta, payload: pessoas }.to_json, campos: %w[id about], teto: 3_000,
                                   trecho: { item: nil, parte: '99' }).texto
    end

    expect(ler.call({ has_more: true })).to include('a última', 'Existem outras páginas')
    expect(ler.call({ count: 60 })).to include('Existem outras páginas')
    expect(ler.call({ count: 20 })).not_to include('Existem outras páginas')
  end

  it 'com "tem mais" e o total informado, vale o total' do
    expect(valor({ 'total_count' => 40, 'page' => 1, 'has_more' => true })).to eq(40)
  end
end
