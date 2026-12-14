require 'rails_helper'

RSpec.describe Autonomia::Automacao::Condicao do
  let(:account) { create(:account) }
  let(:contato) { create(:contact, account: account, custom_attributes: { 'placa' => 'ABC1D23', 'renda' => '3500' }) }
  let(:conversa) { create(:conversation, account: account, contact: contato, status: :resolved) }
  let(:valores) { Autonomia::Automacao::Valores.new(alvo: conversa, quem: nil) }

  before { conversa.update_labels(%w[vip pos-venda]) }

  def verdadeira?(condicao) = described_class.new(condicao, valores).verdadeira?
  def campo(caminho, operacao, valor = nil) = { 'campo' => { '$valor' => caminho }, 'op' => operacao, 'valor' => valor }

  it 'compara igual e diferente' do
    expect(verdadeira?(campo('conversa.status', 'igual', 'resolved'))).to be(true)
    expect(verdadeira?(campo('conversa.status', 'diferente', 'resolved'))).to be(false)
  end

  it 'compara igual e diferente como número quando os dois lados são números', :aggregate_failures do
    expect(verdadeira?(campo('contato.atributos.renda', 'igual', 3500))).to be(true)
    expect(verdadeira?(campo('contato.atributos.renda', 'igual', '3500.0'))).to be(true)
    expect(verdadeira?(campo('contato.atributos.renda', 'diferente', '3500.00'))).to be(false)
    expect(verdadeira?(campo('contato.atributos.placa', 'igual', 'ABC1D23'))).to be(true)
  end

  it 'procura na lista de etiquetas' do
    expect(verdadeira?(campo('conversa.etiquetas', 'contem', 'vip'))).to be(true)
    expect(verdadeira?(campo('conversa.etiquetas', 'nao_contem', 'vip'))).to be(false)
  end

  # #3474: "contém" numa lista acha o item; num texto, o pedaço, sem maiúscula nem acento.
  it 'procura o pedaço no texto, sem diferenciar maiúscula nem acento', :aggregate_failures do
    contato.update!(name: 'Seguro Automóvel sem complicação')

    expect(verdadeira?(campo('contato.nome', 'contem', 'auto'))).to be(true)
    expect(verdadeira?(campo('contato.nome', 'contem', 'AUTOMOVEL'))).to be(true)
    expect(verdadeira?(campo('contato.nome', 'contem', 'caminhão'))).to be(false)
    expect(verdadeira?(campo('contato.nome', 'nao_contem', 'caminhão'))).to be(true)
    expect(verdadeira?(campo('contato.nome', 'nao_contem', 'auto'))).to be(false)
  end

  it 'na lista de etiquetas, "contém" continua achando só o item inteiro', :aggregate_failures do
    expect(verdadeira?(campo('conversa.etiquetas', 'contem', 'vi'))).to be(false)
    expect(verdadeira?(campo('conversa.etiquetas', 'contem', 'pos-venda'))).to be(true)
  end

  it 'texto ausente ou pedaço vazio não casa com "contém"', :aggregate_failures do
    expect(verdadeira?(campo('contato.atributos.cpf', 'contem', 'x'))).to be(false)
    expect(verdadeira?(campo('contato.nome', 'contem', ''))).to be(false)
  end

  it 'compara número, e dá falso quando um dos lados não é número' do
    expect(verdadeira?(campo('contato.atributos.renda', 'maior', 3000))).to be(true)
    expect(verdadeira?(campo('contato.atributos.renda', 'menor', 3000))).to be(false)
    expect(verdadeira?(campo('contato.atributos.placa', 'maior', 3000))).to be(false)
  end

  it 'trata valor ausente como vazio, sem erro' do
    expect(verdadeira?(campo('contato.atributos.cpf', 'vazio'))).to be(true)
    expect(verdadeira?(campo('contato.atributos.cpf', 'igual', 'x'))).to be(false)
    expect(verdadeira?(campo('contato.atributos.placa', 'preenchido'))).to be(true)
  end

  it 'em número ou id, "contém" é o valor inteiro: "etapa contém 1" não acha a etapa 11' do
    expect(described_class.contem?(11, 1)).to be(false)
    expect(described_class.contem?(11, '1')).to be(false)
    expect(described_class.contem?(BigDecimal('115.5'), '15')).to be(false)
    expect(described_class.contem?(11, '11')).to be(true)
    expect(described_class.contem?(1, '1.0')).to be(true)
    expect(verdadeira?(campo('contato.id', 'contem', contato.id.to_s))).to be(true)
    expect(verdadeira?(campo('contato.id', 'nao_contem', contato.id.to_s))).to be(false)
  end

  it 'em texto, "contém" segue achando o pedaço, e texto com byte inválido não derruba a condição' do
    ruim = "Seguro \xFF Automóvel".dup.force_encoding(Encoding::UTF_8)

    expect(described_class.contem?('Seguro Automóvel', 'auto')).to be(true)
    expect(described_class.contem?(ruim, 'AUTO')).to be(true)
    expect(described_class.contem?("Seguro Auto \xE9".b, 'auto')).to be(true)
    expect(described_class.contem?('Seguro', "auto \xFF".dup.force_encoding(Encoding::UTF_8))).to be(false)
  end

  it 'junta com todas e alguma' do
    sim = campo('conversa.status', 'igual', 'resolved')
    nao = campo('conversa.etiquetas', 'contem', 'perdido')

    expect(verdadeira?({ 'todas' => [sim, nao] })).to be(false)
    expect(verdadeira?({ 'alguma' => [sim, nao] })).to be(true)
  end

  it 'diz qual condição passou, também dentro do grupo (#3482)' do
    sim = campo('conversa.status', 'igual', 'resolved')
    nao = campo('conversa.etiquetas', 'contem', 'perdido')
    condicao = { 'todas' => [sim, { 'alguma' => [nao, sim] }, { 'alguma' => [nao] }] }

    expect(described_class.new(condicao, valores).detalhe).to eq(
      passou: false,
      filhas: [{ passou: true }, { passou: true, filhas: [{ passou: false }, { passou: true }] },
               { passou: false, filhas: [{ passou: false }] }]
    )
    expect(described_class.new(sim, valores).detalhe).to eq(passou: true)
  end

  it 'lista os caminhos que lê, para o salvar conferir' do
    condicao = { 'todas' => [campo('conversa.status', 'vazio'), { 'alguma' => [campo('contato.nome', 'vazio')] }] }

    expect(described_class.caminhos(condicao)).to eq(%w[conversa.status contato.nome])
  end
end
