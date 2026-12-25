require 'rails_helper'

# #4082 — a lista de várias páginas vem numa leitura só, enquanto couber.
RSpec.describe Autonomia::Guide::PaginasSeguintes do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:consulta) { Autonomia::Guide::Consulta.new(account: conta, user: conta_e_admin.last) }
  let(:lidas) { [] }

  # Uma plataforma de 10 em 10, com `total` itens; `informa` diz se ela conta o total.
  def plataforma_com(total, informa: true, extra: {})
    interna = instance_double(Autonomia::Guide::ChamadaInterna)
    allow(Autonomia::Guide::ChamadaInterna).to receive(:new).and_return(interna)
    allow(interna).to receive(:chamar) do |_metodo, _caminho, filtros:|
      pagina = (filtros['page'] || 1).to_i
      lidas << pagina
      itens = (1..total).map { |n| { id: n, name: "Item #{n}" }.merge(extra) }.each_slice(10).to_a[pagina - 1] || []
      corpo = { payload: itens, meta: informa ? { count: total } : {} }.to_json
      Autonomia::Guide::ChamadaInterna::Resposta.new(codigo: '200', corpo: corpo)
    end
  end

  def ler(filtros = {}, campos: %w[id name], **)
    consulta.ler('contacts', {}, filtros, campos: campos, teto: 6_000, **)
  end

  def itens(texto) = JSON.parse(texto.split(' [NOTA INTERNA').first)

  it 'traz todas as páginas e para no total', :aggregate_failures do
    plataforma_com(34)
    texto = ler

    expect(itens(texto).pluck('id')).to eq((1..34).to_a)
    expect(texto).to include('34 no total')
    expect(texto).not_to include('O resto começa')
    expect(lidas).to eq([1, 2, 3, 4])
  end

  it 'sem o total da plataforma, para quando a página não traz nada novo', :aggregate_failures do
    plataforma_com(12, informa: false)

    expect(itens(ler).size).to eq(12)
    expect(lidas).to eq([1, 2, 3])
  end

  it 'sem o total, não diz quantos faltam', :aggregate_failures do
    plataforma_com(300, informa: false)

    expect(ler).to include('NÃO está completa. O resto começa na página')
  end

  it 'o id lido numa página seguinte conta como lido' do
    plataforma_com(34)
    operador = Autonomia::Guide::Contexto.new(account: conta, user: conta_e_admin.last)
    Autonomia::Agents::Tools::Native::GuiaLeitura.new(
      agent: nil, params: { 'recurso' => 'contacts', 'campos' => %w[id name] }, operador: operador
    ).call

    expect(operador.nao_lidos({ 'contactId' => '34' })).to eq({})
  end

  it 'não procura outra página quando a plataforma diz que acabou' do
    resumir = ->(corpo) { Autonomia::Guide::Resumo.new(corpo: corpo, campos: %w[id], teto: 6_000) }
    corpo = { payload: [{ id: 1 }], meta: { has_more: false } }.to_json

    expect { |bloco| described_class.new(corpo: corpo, filtros: {}, resumir: resumir).texto(&bloco) }.not_to yield_control
  end

  it 'para no limite e diz qual é a próxima página', :aggregate_failures do
    stub_const("#{described_class}::MAX_PAGINAS", 6)
    plataforma_com(300)
    texto = ler

    expect(itens(texto).size).to eq(60)
    expect(texto).to include('300 no total', 'páginas 1 a 6', 'NÃO está completa (faltam 240)', 'começa na página 7')
  end

  it 'da página 7 em diante segue juntando, até a última', :aggregate_failures do
    plataforma_com(100)
    texto = ler({ 'page' => '7' })

    expect(itens(texto).pluck('id')).to eq((61..100).to_a)
    expect(lidas).to eq([7, 8, 9, 10])
    expect(texto).not_to include('O resto começa')
  end

  it 'só junta página que cabe inteira', :aggregate_failures do
    plataforma_com(300, extra: { about: 'x' * 150 })
    texto = ler(campos: %w[id name about])

    expect(itens(texto).size % 10).to eq(0)
    expect(texto.length).to be <= 6_000
    expect(texto).to include('O resto começa')
  end

  it 'a página que falha não perde o que já veio' do
    plataforma_com(34)
    interna = Autonomia::Guide::ChamadaInterna.new(user: nil)
    primeira = interna.chamar(:get, '', filtros: {})
    allow(interna).to receive(:chamar).and_invoke(->(*, **) { primeira }, ->(*, **) { raise 'caiu' })

    expect(itens(ler).size).to eq(10)
  end

  it 'lê uma página só quando ninguém disse os campos, ou o item veio com a página', :aggregate_failures do
    plataforma_com(34)
    ler(campos: nil)
    ler({ 'page' => '1' }, trecho: { item: '23' })

    expect(lidas).to eq([1, 1])
  end

  it 'acha o item na página em que ele está, para ler a parte seguinte do texto', :aggregate_failures do
    plataforma_com(34, extra: { about: "#{'a' * 6_000}fim do texto" })

    expect(ler(campos: %w[about], trecho: { item: '23', parte: '2' })).to include('fim do texto', 'parte 2 de 2')
    expect(lidas).to eq([1, 2, 3])
  end

  it 'para na primeira página quando o item já está nela, e diz quando ele não existe', :aggregate_failures do
    plataforma_com(34)

    expect(ler(trecho: { item: '3' })).to include('Item 3')
    expect(lidas).to eq([1])
    expect(ler(trecho: { item: '999' })).to include('O item 999 não está nas páginas 1 a 4', 'A lista acaba aí')
  end

  it 'parou no limite sem achar o item: diz o que já leu e qual é a próxima página', :aggregate_failures do
    stub_const("#{described_class}::MAX_PAGINAS", 6)
    plataforma_com(300)
    texto = ler(trecho: { item: '299' })

    expect(texto).to include('O item 299 não está nas páginas 1 a 6', 'é a página 7')
    expect(lidas).to eq([1, 2, 3, 4, 5, 6])
  end

  it 'a página que falhou não conta como lida: ela é a próxima' do
    plataforma_com(34)
    interna = Autonomia::Guide::ChamadaInterna.new(user: nil)
    primeira = interna.chamar(:get, '', filtros: {})
    allow(interna).to receive(:chamar).and_invoke(->(*, **) { primeira }, ->(*, **) { raise 'caiu' })

    expect(ler(trecho: { item: '23' })).to include('O item 23 não está na página 1', 'é a página 2')
  end

  it 'planilha exportada lida com campos chega como texto' do
    planilha = Autonomia::Guide::ChamadaInterna::Resposta.new(codigo: '200', corpo: "nome,nota\nAna,5\n")
    allow(Autonomia::Guide::ChamadaInterna).to receive(:new)
      .and_return(instance_double(Autonomia::Guide::ChamadaInterna, chamar: planilha))

    expect(consulta.ler('csat_survey_responses/download', {}, {}, campos: %w[nome], teto: 6_000)).to include('Ana,5')
  end

  # Contra a aplicação: contatos vêm de 15 em 15.
  it 'junta as páginas da plataforma de verdade' do
    40.times { |n| conta.contacts.create!(name: "Contato #{n}", phone_number: "+5511900000#{format('%03d', n)}") }

    expect(itens(ler).pluck('name').uniq.size).to eq(40)
  end
end
