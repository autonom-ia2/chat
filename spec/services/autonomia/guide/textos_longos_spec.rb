require 'rails_helper'

# #4082 (termo 1.7) — e-mail, nota ou planilha comprida: o Guia sabe até onde leu e consegue ler o resto.
RSpec.describe Autonomia::Guide::TextosLongos do
  let(:teto) { Autonomia::Agents::Tools::Native::GuiaLeitura::TETO }
  # Quebras de linha e aspas, que o JSON escreve com dois caracteres: é o e-mail de verdade.
  let(:email) { "#{(1..2_500).map { |n| %(Linha "#{n}" do e-mail) }.join("\n")}\nFIM-DO-EMAIL" }

  def ler(corpo, campos: nil, trecho: { item: nil, parte: nil })
    corpo = corpo.to_json unless corpo.is_a?(String)
    Autonomia::Guide::Resumo.new(corpo: corpo, campos: campos, teto: teto, trecho: trecho).texto
  end

  def dados(texto) = JSON.parse(texto.split(' [NOTA INTERNA').first)

  describe 'numa lista' do
    let(:lista) { { payload: [{ id: 7, content: 'oi' }, { id: 8, content: email }] } }

    it 'o texto comprido mostra o começo e o tamanho, em vez de sumir', :aggregate_failures do
      lido = ler(lista)

      expect(dados(lido).last['content']).to start_with('Linha "1"').and include("só o começo de #{email.length} caracteres")
      expect(dados(lido).first['content']).to eq('oi')
      expect(lido).to include('repita esta leitura com `item`')
    end

    it 'pedindo o item e o campo, as partes juntas são o texto inteiro', :aggregate_failures do
      primeira = ler(lista, campos: %w[id content], trecho: { item: '8', parte: nil })
      total = primeira.split('esta é a parte 1 de ').last.to_i
      partes = (1..total).map do |parte|
        lido = ler(lista, campos: %w[id content], trecho: { item: '8', parte: parte.to_s })
        expect(lido.length).to be <= teto
        dados(lido)['content']
      end

      expect(total).to be > 1
      expect(partes.join).to eq(email)
    end

    it 'texto que cabe vem inteiro, sem marca nem aviso', :aggregate_failures do
      lido = ler({ payload: [{ id: 7, content: 'a' * 3_000 }] }, campos: %w[id content])

      expect(dados(lido)).to eq([{ 'id' => 7, 'content' => 'a' * 3_000 }])
      expect(lido).not_to include('só o começo')
    end

    it 'dois textos compridos no mesmo pedido: o que não coube é dito' do
      lido = ler({ payload: [{ id: 7, a: email, b: email }] }, campos: %w[id a b])

      expect(dados(lido).first['nao_couberam'].size).to eq(1)
    end

    it 'item que não está na página é dito, sem inventar' do
      expect(ler(lista, trecho: { item: '99', parte: nil })).to include('O item 99 não está nesta página')
    end
  end

  describe 'num registro só' do
    let(:registro) { { id: 5, subject: 'Renovação', body: email, extra: 'x' * 3_000 } }

    it 'não cabe: vem em partes, sem deixar campo de fora', :aggregate_failures do
      total = ler(registro).split('esta é a parte 1 de ').last.to_i
      partes = (1..total).map { |parte| dados(ler(registro, trecho: { item: nil, parte: parte.to_s })) }

      expect(partes.flat_map(&:keys).uniq).to match_array(%w[id subject body extra])
      expect(partes.filter_map { |parte| parte['body'] }.join).to eq(email)
    end

    it 'com campos, traz só eles e diz qual não existe', :aggregate_failures do
      lido = ler(registro, campos: %w[subject extra nome])

      expect(dados(lido)).to eq('subject' => 'Renovação', 'extra' => 'x' * 3_000)
      expect(lido).to include('não vieram: nome')
    end
  end

  describe 'planilha exportada (texto que não é JSON)' do
    let(:planilha) { "nome,valor\n#{(1..4_000).map { |n| "Cliente #{n},#{n}" }.join("\n")}\n" }

    it 'diz quantas linhas existem e lê a parte pedida', :aggregate_failures do
      lido = ler(planilha)
      expect(lido).to start_with('nome,valor').and include('[parte 1 de', 'tem 4001 linhas')
      expect(lido.length).to be <= teto

      ultima = lido.split('[parte 1 de ').last.to_i.to_s
      expect(ler(planilha, trecho: { item: nil, parte: ultima })).to include('Cliente 4000,4000')
    end
  end

  # A resposta de uma ação passa pelo mesmo resumo: "repita" ali faria a ação de novo.
  it 'a resposta de uma ação leva a marca, nunca o convite a repetir', :aggregate_failures do
    lido = Autonomia::Guide::Resumo.new(corpo: { payload: [{ id: 8, content: email }] }.to_json, teto: teto).texto

    expect(lido).to include('só o começo')
    expect(lido).not_to include('repita esta leitura')
  end

  it 'lista comprida de valores simples diz quantos ficaram de fora', :aggregate_failures do
    lido = ler(Array.new(3_000) { |n| "etiqueta-#{n}" })

    expect(dados(lido)).to include('etiqueta-0')
    expect(lido).to include('são 3000 nesta leitura', '`parte` 2')
  end
end
