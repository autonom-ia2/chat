require 'rails_helper'

# #4082 — o registro grande vem em partes, e juntas elas são o registro todo.
RSpec.describe Autonomia::Guide::EmPartes do
  def ler_tudo(dados, teto:)
    em_partes = described_class.new(dados, teto: teto)
    (1..em_partes.partes.size).map { |numero| em_partes.texto(numero) }
  end

  def json(texto) = JSON.parse(texto.split(' [NOTA INTERNA').first)

  it 'o que cabe vem inteiro, sem aviso' do
    expect(described_class.new({ 'id' => 1 }, teto: 1_000).texto).to eq('{"id":1}')
  end

  it 'a conversa com 200 mensagens: nenhuma falta, nenhuma repete, e cada parte cabe', :aggregate_failures do
    mensagens = (1..200).map { |n| { 'id' => n, 'content' => "Mensagem #{n} \"com aspas\"" } }
    textos = ler_tudo({ 'id' => 9, 'messages' => mensagens }, teto: 2_000)

    expect(textos.size).to be > 1
    expect(textos.map(&:length).max).to be <= 2_000
    expect(textos.flat_map { |texto| json(texto)['messages'] }.compact).to eq(mensagens)
    expect(textos.first).to include("parte 1 de #{textos.size}", '`parte` 2')
    expect(textos.last).to include('a última')
  end

  it 'o texto enorme dentro de um item desce com o caminho no nome, e as partes juntas são ele', :aggregate_failures do
    email = (1..2_000).map { |n| %(Linha "#{n}") }.join("\n")
    textos = ler_tudo({ 'messages' => [{ 'id' => 1, 'content' => 'oi' }, { 'id' => 2, 'content' => email }] }, teto: 3_000)

    expect(textos.map(&:length).max).to be <= 3_000
    expect(textos.filter_map { |texto| json(texto)['messages[1].content'] }.join).to eq(email)
  end

  it 'a parte além da última é a última' do
    expect(described_class.new({ 'lista' => (1..900).to_a }, teto: 1_000).texto('99')).to include('a última')
  end
end
