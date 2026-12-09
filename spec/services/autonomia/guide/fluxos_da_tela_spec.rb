require 'rails_helper'

# Conta 16 (05/10/2026): na tela de criar automação, o pedido longo trouxe fluxos da Prospecção e
# deixou de fora o da própria tela e o do Decisor. Os fluxos da tela agora entram sempre.
RSpec.describe Autonomia::Guide::FluxosDaTela do
  let(:account) { create(:account) }
  let!(:criar) { fluxo(1, "### Criar automacao conversando\n- rota: `automacoes_nova` - `/automacoes/nova`\n- cobre: automacoes_editar") }
  let!(:decisor) { fluxo(2, "### Usar um Decisor\n- rota: `automacoes_lista` - `/automacoes`\n- cobre: automacoes_nova, automacoes_editar") }
  let!(:lista) { fluxo(3, "### Ver automacoes\n- rota: `automacoes_lista` - `/automacoes`") }
  let!(:parecido) { fluxo(4, "### Outra tela\n- rota: `automacoes_nova_x` - `/x`") }
  let(:agent) { Autonomia::Agents::Agent.create!(account: account, name: 'Guia', agent_type: 'support') }
  let(:source) do
    Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'md', status: :ready,
                                      review_status: 'accepted', review_summary: 'Mapa do Guia.', quality_score: 9)
  end

  def fluxo(indice, conteudo)
    Autonomia::Agents::KnowledgeEntry.create!(account: account, agent: agent, source: source, chunk_index: indice,
                                              status: :ready, content: conteudo, embedding: [1.0] + Array.new(1535, 0.0))
  end

  it 'traz o fluxo da tela e os que dizem cobrir a tela, e só eles' do
    expect(described_class.para(agent, 'automacoes_nova')).to eq([criar, decisor])
    expect(described_class.para(agent, 'automacoes_editar')).to eq([criar, decisor])
    expect(described_class.para(agent, 'automacoes_lista')).to eq([decisor, lista])
    expect(described_class.para(agent, 'automacoes_nova')).not_to include(parecido)
  end

  # #3570: o fluxo longo é semeado em pedaços, todos com a rota. Entra o primeiro pedaço de cada fluxo.
  it 'traz um pedaço por fluxo, o primeiro' do
    vetor = [1.0] + Array.new(1535, 0.0)
    partes = [5, 6].map do |indice|
      Autonomia::Agents::KnowledgeEntry.create!(account: account, agent: agent, source: source, chunk_index: indice, status: :ready,
                                                content: "### Fluxo longo\n- rota: `relatorios` - `/r`\n\nparte #{indice}",
                                                metadata: { 'bloco' => 4, 'parte' => indice - 5 }, embedding: vetor)
    end

    expect(described_class.para(agent, 'relatorios')).to eq([partes.first])
  end

  it 'sem tela ou sem agente, não traz nada' do
    expect(described_class.para(agent, '')).to eq([])
    expect(described_class.para(nil, 'automacoes_nova')).to eq([])
  end

  # Conta 16 (05/10/2026): na tela de editar automação o modelo respondeu a partir de um fluxo fixo, e a
  # confiança leu `neighbor_distance` dele — que só existe no que veio da busca por vetor. NoMethodError,
  # e o Guia ficou sem resposta.
  it 'o fluxo fixo usado na resposta conta como casamento forte, como o achado por palavra' do
    answerer = Autonomia::Agents::Answerer.new(agent: agent, query: 'quero alterar a automação', fixos: [criar])
    fixos = described_class.para(agent, 'automacoes_editar')

    expect(answerer.send(:retrieval_strong?, fixos, [{ id: criar.id }])).to be(true)
  end

  it 'o Answerer põe os fixos antes dos achados, sem repetir e dentro do teto' do
    # Os ids dos doubles começam acima de todo registro real: na CI paralela um id fixo (100 + i) já caiu
    # sobre o do `criar`, o dedupe o descartou e vieram 11 trechos em vez de 12 (#1981).
    base = [criar, decisor, lista, parecido].map(&:id).max + 1000
    achados = Array.new(Autonomia::Agents::Config::ANSWER_TOP_K) { |i| instance_double(Autonomia::Agents::KnowledgeEntry, id: base + i) }
    achados[3] = decisor
    answerer = Autonomia::Agents::Answerer.new(agent: agent, query: 'oi', fixos: [criar, decisor])

    juntos = answerer.send(:com_fixos, achados)

    expect(juntos.first(2)).to eq([criar, decisor])
    expect(juntos.size).to eq(Autonomia::Agents::Config::ANSWER_TOP_K)
    expect(juntos.count { |trecho| trecho.id == decisor.id }).to eq(1)
  end
end
