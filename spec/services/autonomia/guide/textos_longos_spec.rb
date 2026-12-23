require 'rails_helper'

# #4082 (termo 1.7) — e-mail, nota ou planilha comprida: o Guia sabe até onde leu e consegue ler o resto.
RSpec.describe Autonomia::Guide::TextosLongos do
  let(:teto) { Autonomia::Agents::Tools::Native::GuiaLeitura::TETO }
  # Quebras de linha e aspas, que o JSON escreve com dois caracteres: é o e-mail de verdade.
  let(:email) { "#{(1..900).map { |n| %(Linha "#{n}" do e-mail) }.join("\n")}\nFIM-DO-EMAIL" }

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
      primeira = dados(ler(lista, campos: %w[id content], trecho: { item: '8', parte: nil })).first['content']
      total = primeira.split('[parte 1 de ').last.to_i
      partes = (1..total).map do |parte|
        lido = ler(lista, campos: %w[id content], trecho: { item: '8', parte: parte.to_s })
        expect(lido.length).to be <= teto
        dados(lido).first['content'].delete_suffix(" [parte #{parte} de #{total}]")
      end

      expect(total).to be > 1
      expect(partes.join).to eq(email)
    end

    it 'texto que cabe vem inteiro, sem marca nem aviso', :aggregate_failures do
      lido = ler({ payload: [{ id: 7, content: 'a' * 3_000 }] }, campos: %w[id content])

      expect(dados(lido)).to eq([{ 'id' => 7, 'content' => 'a' * 3_000 }])
      expect(lido).not_to include('parte 1')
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

    it 'cortado, diz quais campos dá para pedir; pedindo, traz só eles', :aggregate_failures do
      expect(ler(registro)).to include('cortada no meio', 'subject, body, extra')

      lido = ler(registro, campos: %w[subject body])
      expect(dados(lido)).to match('subject' => 'Renovação', 'body' => a_string_including('[parte 1 de'))
    end
  end

  describe 'planilha exportada (texto que não é JSON)' do
    let(:planilha) { "nome,valor\n#{(1..2_000).map { |n| "Cliente #{n},#{n}" }.join("\n")}\n" }

    it 'diz quantas linhas existem e lê a parte pedida', :aggregate_failures do
      lido = ler(planilha)
      expect(lido).to start_with('nome,valor').and include('[parte 1 de', 'tem 2001 linhas')
      expect(lido.length).to be <= teto

      ultima = lido.split('[parte 1 de ').last.to_i.to_s
      expect(ler(planilha, trecho: { item: nil, parte: ultima })).to include('Cliente 2000,2000')
    end
  end

  # A resposta de uma ação passa pelo mesmo resumo: "repita" ali faria a ação de novo.
  it 'a resposta de uma ação leva a marca, nunca o convite a repetir', :aggregate_failures do
    lido = Autonomia::Guide::Resumo.new(corpo: { payload: [{ id: 8, content: email }] }.to_json, teto: teto).texto

    expect(lido).to include('só o começo')
    expect(lido).not_to include('repita esta leitura')
  end

  it 'lista comprida de valores simples diz quantos ficaram de fora', :aggregate_failures do
    lido = ler(Array.new(1_000) { |n| "etiqueta-#{n}" })

    expect(dados(lido)).to include('etiqueta-0')
    expect(lido).to include('são 1000 nesta leitura')
  end
end
