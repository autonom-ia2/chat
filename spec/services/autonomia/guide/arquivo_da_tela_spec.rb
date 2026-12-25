require 'rails_helper'

# O Guia lê o conteúdo do arquivo que a pessoa abre na tela, e nunca recebe o link assinado (#4082).
RSpec.describe Autonomia::Guide::ArquivoDaTela do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:interna) { instance_double(Autonomia::Guide::ChamadaInterna) }
  let(:link) { 'https://arquivos.exemplo.org/contrato?assinatura=abc' }
  let(:codigo) { '200' }
  let(:texto) { 'A franquia é de R$ 500.' }
  let(:agente) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'support', mode: :guided, status: :draft,
                                     enabled: false, actuation: :external)
  end
  let(:fonte) { agente.sources.create!(account: account, source_type: 'txt', reference: 'regras.txt', status: :ready) }
  let(:pedido) do
    { 'recurso' => 'autonomia/agents/:agent_id/sources/:source_id/file',
      'parametros_json' => { agent_id: fonte.autonomia_agent_id, source_id: fonte.id }.to_json }
  end

  before do
    allow(Autonomia::Guide::ChamadaInterna).to receive(:new).and_return(interna)
    allow(interna).to receive(:chamar) { Autonomia::Guide::ChamadaInterna::Resposta.new(codigo: codigo, corpo: { url: link }.to_json) }
    fonte.file.attach(io: StringIO.new(texto.dup), filename: 'regras.txt', content_type: 'text/plain')
  end

  def guardar_trecho(texto, posicao)
    Autonomia::Agents::KnowledgeEntry.create!(account: account, agent: agente, source: fonte, content: texto, chunk_index: posicao)
  end

  def ler(params = pedido)
    operador = Autonomia::Guide::Contexto.new(account: account, user: admin)
    Autonomia::Agents::Tools::Native::GuiaLeitura.new(agent: nil, params: params, operador: operador).call
  end

  it 'entrega o texto do arquivo, sem o link', :aggregate_failures do
    lido = ler

    expect(JSON.parse(lido)).to eq('arquivo' => 'regras.txt', described_class::TEXTO => texto)
    expect(lido).not_to include('assinatura')
  end

  it 'a leitura inteira em JSON e a crua também não levam o link', :aggregate_failures do
    consulta = Autonomia::Guide::Consulta.new(account: account, user: admin)
    ids = { 'agent_id' => fonte.autonomia_agent_id.to_s, 'source_id' => fonte.id.to_s }

    expect(consulta.json(pedido['recurso'], ids)).to include(described_class::TEXTO => texto)
    expect(consulta.ler_cru(pedido['recurso'], ids).corpo).not_to include('assinatura')
  end

  context 'when a plataforma diz que a pessoa não pode abrir' do
    let(:codigo) { '401' }

    it 'o arquivo não é lido', :aggregate_failures do
      expect(Autonomia::Guide::LeitorDeMidia).not_to receive(:new)
      expect(ler).to include('não tem acesso')
    end
  end

  context 'with um arquivo comprido' do
    let(:texto) { (1..3000).map { |n| "Cláusula #{n}: texto de exemplo." }.join("\n") }

    it 'vem em partes, até o fim', :aggregate_failures do
      primeira = ler
      expect(JSON.parse(primeira.split(' [NOTA INTERNA').first)[described_class::TEXTO]).to start_with('Cláusula 1:')
      partes = primeira.split('esta é a parte 1 de ').last.to_i
      lido = (1..partes).map { |parte| JSON.parse(ler(pedido.merge('parte' => parte.to_s)).split(' [NOTA INTERNA').first)[described_class::TEXTO] }

      expect(lido.join).to eq(texto)
    end
  end

  it 'arquivo sem texto e arquivo que não abriu dizem o que houve, sem o link', :aggregate_failures do
    leitor = instance_double(Autonomia::Guide::LeitorDeMidia, ler: '')
    allow(Autonomia::Guide::LeitorDeMidia).to receive(:new).and_return(leitor)
    expect(JSON.parse(ler)).to eq('arquivo' => 'regras.txt', 'sem_texto' => described_class::SEM_TEXTO)

    allow(leitor).to receive(:ler).and_raise(ActiveStorage::FileNotFoundError)
    expect(JSON.parse(ler)).to eq('erro' => described_class::NAO_ABRIU)
  end

  it 'a fonte escaneada sai do que a base do agente guardou, na ordem' do
    allow(Autonomia::Guide::LeitorDeMidia).to receive(:new).and_return(instance_double(Autonomia::Guide::LeitorDeMidia, ler: ''))
    guardar_trecho('Segundo', 1)
    guardar_trecho('Primeiro', 0)

    expect(JSON.parse(ler)).to include(described_class::TEXTO => "Primeiro\n\nSegundo", 'de_onde' => described_class::DOS_TRECHOS)
  end

  it 'a fonte enorme também, sem abrir o original', :aggregate_failures do
    stub_const("#{described_class}::MUITOS_TRECHOS", 1)
    2.times { |n| guardar_trecho("Trecho #{n}", n) }

    expect(Autonomia::Guide::LeitorDeMidia).not_to receive(:new)
    expect(JSON.parse(ler)).to include(described_class::TEXTO => "Trecho 0\n\nTrecho 1")
  end

  it 'o PDF do seguro é o desta conta', :aggregate_failures do
    seguro = create(:carteira_apolice, account: account)
    de_outra = create(:carteira_apolice)
    [seguro, de_outra].each do |apolice|
      apolice.pdf.attach(io: Rails.root.join('spec/assets/sample.pdf').open, filename: 'apolice.pdf', content_type: 'application/pdf')
    end
    allow(Autonomia::Guide::LeitorDeMidia).to receive(:new).and_return(instance_double(Autonomia::Guide::LeitorDeMidia, ler: 'Vigência'))

    expect(JSON.parse(ler('recurso' => 'relacionamentos/seguros/:id/pdf', 'parametros_json' => { id: seguro.id }.to_json)))
      .to eq('arquivo' => 'apolice.pdf', described_class::TEXTO => 'Vigência')
    expect(JSON.parse(ler('recurso' => 'relacionamentos/seguros/:id/pdf', 'parametros_json' => { id: de_outra.id }.to_json)))
      .to eq('erro' => described_class::NAO_ABRIU)
  end

  it 'as outras leituras passam como vieram' do
    corpo = { payload: [] }.to_json
    caminho = Autonomia::Guide::Rotas.caminho(account.id, %w[relacionamentos seguros 5])

    expect(described_class.new(account).na_leitura(caminho, corpo)).to eq(corpo)
  end
end
