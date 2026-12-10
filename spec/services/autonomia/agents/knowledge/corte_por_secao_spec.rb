require 'rails_helper'

# #1431 (F1) — o corte por seção: os blocos que o formato entrega (título com nível, parágrafo, página) viram trechos de
# uma seção só, cada um começando pelo caminho (Documento › Seção › Subseção), com as páginas de onde veio.
RSpec.describe Autonomia::Agents::Knowledge::CortePorSecao do
  def titulo(texto, nivel, pagina = 1)
    { tipo: :titulo, nivel: nivel, texto: texto, pagina: pagina }
  end

  def paragrafo(texto, pagina = 1)
    { tipo: :paragrafo, texto: texto, pagina: pagina }
  end

  def cortar(blocos, **opcoes)
    described_class.new(blocos, documento: 'Condicoes Gerais', **opcoes).trechos
  end

  let(:franquia) { 'A franquia e o valor que o segurado paga em cada sinistro de dano parcial ao veiculo segurado.' * 3 }
  let(:reducao) { 'Quem contrata a franquia reduzida paga menos no sinistro e um premio maior na contratacao do seguro.' }

  it 'starts every piece with the path of titles and keeps one section per piece', :aggregate_failures do
    trechos = cortar([titulo('3. COBERTURAS', 1), titulo('3.1 Franquia', 2), paragrafo(franquia),
                      titulo('3.2 Guincho', 2), paragrafo('O guincho atende ate 200 km do local do evento, em todo o pais. ' * 4)])

    expect(trechos.size).to eq(2)
    expect(trechos.first[:text]).to eq("Condicoes Gerais › 3. COBERTURAS › 3.1 Franquia\n\n#{franquia}")
    expect(trechos.last[:text]).to start_with('Condicoes Gerais › 3. COBERTURAS › 3.2 Guincho')
    expect(trechos.first[:metadata]).to include(caminho: ['Condicoes Gerais', '3. COBERTURAS', '3.1 Franquia'],
                                                section_heading: '3.1 Franquia')
    expect(trechos.map { |trecho| trecho[:metadata][:secao_id] }.uniq.size).to eq(2)
  end

  it 'closes a subsection when a title of the same or a higher level comes' do
    trechos = cortar([titulo('3. COBERTURAS', 1), titulo('3.1 Franquia', 2), paragrafo(franquia),
                      titulo('4. EXCLUSOES', 1), paragrafo('Nao ha cobertura para o veiculo usado em competicao de qualquer tipo.')])

    expect(trechos.last[:text]).to start_with("Condicoes Gerais › 4. EXCLUSOES\n\n")
  end

  it 'keeps the pages the piece came from' do
    trechos = cortar([titulo('3.1 Franquia', 1, 4), paragrafo(franquia, 4), paragrafo(reducao, 5)])

    expect(trechos.first[:paginas]).to eq([4, 5])
  end

  it 'joins a section below the floor with the next sibling, so a two-line definition is not a piece alone' do
    trechos = cortar([titulo('Definicoes', 1), titulo('Avaria', 2), paragrafo('Dano ao veiculo.'),
                      titulo('Franquia', 2), paragrafo(franquia)])

    expect(trechos.size).to eq(1)
    expect(trechos.first[:text]).to include("Avaria\nDano ao veiculo.", franquia)
  end

  it 'splits a long section by paragraph, repeating the last paragraph at the start of the next piece', :aggregate_failures do
    paragrafos = (1..6).map { |n| paragrafo("Paragrafo #{n}: #{'regra da cobertura do seguro ' * 10}") }
    trechos = cortar([titulo('Regras', 1), *paragrafos], maximo: 700).select { |trecho| trecho[:metadata][:material_type] == 'secao' }

    expect(trechos.size).to be > 1
    expect(trechos).to all(satisfy { |trecho| trecho[:text].start_with?('Condicoes Gerais › Regras') })
    ultimo_do_primeiro = trechos.first[:text].split("\n\n").last
    expect(trechos.second[:text].split("\n\n")[1]).to eq(ultimo_do_primeiro)
  end

  it 'never cuts a paragraph longer than the maximum in the middle of a word' do
    longo = "#{'O segurado deve avisar a seguradora logo que souber do sinistro. ' * 30}Fim."
    trechos = cortar([titulo('Aviso', 1), paragrafo(longo)], maximo: 600)

    corpo = trechos.map { |trecho| trecho[:text].delete_prefix("Condicoes Gerais › Aviso\n\n") }
    expect(corpo).to all(satisfy { |texto| texto.length <= 600 && longo.include?(texto) })
  end

  it 'puts the text before the first title under the document name' do
    trechos = cortar([paragrafo('Bem-vindo ao seguro. Leia com atencao todas as condicoes deste contrato.'),
                      titulo('1. OBJETIVO', 1), paragrafo(franquia)])

    expect(trechos.first[:text]).to start_with("Condicoes Gerais\n\nBem-vindo")
  end

  it 'gives the metadata the Ingestor and the Retriever read', :aggregate_failures do
    metadata = cortar([titulo('3.1 Franquia', 1), paragrafo(franquia)]).first[:metadata]

    expect(metadata).to include(material_type: 'secao', char_span: a_value > 0)
    expect(metadata[:keywords]).to include('franquia')
  end

  it 'never drops a title with nothing under it: a short bold list item read as a title keeps its text', :aggregate_failures do
    trechos = cortar([titulo('5. EXCLUSOES', 1), titulo('j) Perdas durante competicoes de qualquer tipo', 2),
                      titulo('k) Acidentes por dirigir sem habilitacao', 2), titulo('6. ACEITACAO', 1), paragrafo(franquia)])
    texto = trechos.pluck(:text).join("\n")

    expect(texto).to include('j) Perdas durante competicoes de qualquer tipo', 'k) Acidentes por dirigir sem habilitacao')
    expect(trechos.last[:text]).to start_with('Condicoes Gerais › 6. ACEITACAO')
  end

  it 'keeps the last page of a paragraph that goes on to the next page' do
    trechos = cortar([titulo('3.1 Franquia', 1, 4), paragrafo(franquia, 4).merge(pagina_fim: 6)])

    expect(trechos.first[:paginas]).to eq([4, 6])
  end

  # #2786 — glossário com o termo em negrito: cada verbete é uma seção pequena. Quem recebe a irmã também escreve o
  # próprio termo no texto, senão a definição dele fica sem o termo e a da irmã fica sob o caminho dele.
  it 'keeps each term next to its own definition when a small section joins the next one' do
    trechos = cortar([titulo('Glossario', 1), titulo('Franquia', 2), paragrafo('Valor que fica por conta do segurado.'),
                      titulo('Sinistro', 2), paragrafo('O acontecimento que causa o prejuizo coberto.')])

    expect(trechos.first[:text]).to eq("Condicoes Gerais › Glossario › Sinistro\n\nFranquia\nValor que fica por conta do segurado." \
                                       "\n\nSinistro\nO acontecimento que causa o prejuizo coberto.")
  end

  it 'never repeats the text of a title read as content when it joins or receives a sibling' do
    trechos = cortar([titulo('5. EXCLUSOES', 1), titulo('j) Perdas em competicoes', 2), titulo('k) Dirigir sem habilitacao', 2),
                      titulo('6. ACEITACAO', 1), paragrafo(franquia)])

    expect(trechos.first[:text]).to eq("Condicoes Gerais › 5. EXCLUSOES › k) Dirigir sem habilitacao\n\n" \
                                       "j) Perdas em competicoes\n\nk) Dirigir sem habilitacao")
  end

  it 'joins a small section only once, so its text never ends under a section two places ahead', :aggregate_failures do
    trechos = cortar([titulo('Definicoes', 1), titulo('Avaria', 2), paragrafo('Dano ao veiculo.'),
                      titulo('Bonus', 2), paragrafo('Desconto na renovacao.'), titulo('Franquia', 2), paragrafo(franquia)])

    avaria = trechos.find { |trecho| trecho[:text].include?('Dano ao veiculo.') }
    expect(avaria[:text]).to start_with('Condicoes Gerais › Definicoes › Bonus')
    expect(trechos.last[:text]).to start_with('Condicoes Gerais › Definicoes › Franquia')
    expect(trechos.last[:text]).not_to include('Dano ao veiculo.')
  end

  it 'keeps a small last section with no sibling after it' do
    trechos = cortar([titulo('Coberturas', 1), paragrafo(franquia), titulo('Ouvidoria', 1), paragrafo('Ligue 0800.')])

    expect(trechos.last[:text]).to eq("Condicoes Gerais › Ouvidoria\n\nLigue 0800.")
  end

  it 'does not join a small section into its own subsection' do
    trechos = cortar([titulo('Assistencia', 1), paragrafo('Servicos 24 horas.'), titulo('Guincho', 2), paragrafo(franquia)])

    expect(trechos.first[:text]).to eq("Condicoes Gerais › Assistencia\n\nServicos 24 horas.")
  end

  it 'loses no paragraph: every block text is in some piece' do
    blocos = [paragrafo('Abertura do contrato.'), titulo('A', 1), paragrafo('Curto.'), titulo('B', 1), paragrafo(franquia),
              titulo('B.1', 2), titulo('B.2', 2), paragrafo(reducao * 20), titulo('C', 1)]
    texto = cortar(blocos, maximo: 500).pluck(:text).join("\n")

    expect(blocos.pluck(:texto).flat_map(&:split).uniq - texto.split).to be_empty
  end

  it 'returns nothing for no blocks' do
    expect(cortar([])).to eq([])
  end

  # PR 1b: na seção longa, o item de lista, o verbete do glossário e a fileira da tabela também viram trecho próprio,
  # para não sumirem diluídos no trecho da seção inteira.
  context 'with items in a long section' do
    let(:abertura) { 'Alem das exclusoes gerais, estarao excluidas da cobertura do seguro:' }
    let(:itens) do
      [abertura, 'a) Quaisquer bens ou acessorios instalados no veiculo, mesmo em decorrencia de sinistro coberto;',
       *('b'..'k').map { |letra| "#{letra}) Perdas ou danos por desgaste, uso ou falha de material do veiculo segurado;" }]
    end
    let(:exclusoes) { { tipo: :paragrafo, texto: itens.join("\n"), itens: itens, pagina: 7 } }

    it 'keeps the section piece and adds one piece per item, with the opening line that introduces the list', :aggregate_failures do
      trechos = cortar([titulo('2. EXCLUSOES', 1, 7), exclusoes])
      de_item = trechos.select { |trecho| trecho[:metadata][:material_type] == 'item' }

      expect(trechos.first[:metadata][:material_type]).to eq('secao')
      expect(de_item.size).to eq(11)
      expect(de_item.first[:text]).to eq("2. EXCLUSOES\n\n#{abertura}\n#{itens[1]}")
      expect(de_item.first[:metadata]).to include(caminho: ['Condicoes Gerais', '2. EXCLUSOES'],
                                                  secao_id: trechos.first[:metadata][:secao_id])
      expect(de_item.first[:paginas]).to eq([7, 7])
    end

    it 'joins a short item to the next one, so a glossary term stays with its definition' do
      verbetes = ['Perda Parcial', "Dano ao veiculo menor que 75% do valor determinado. #{('Texto da definicao. ' * 8).strip}",
                  'Premio', "Valor pago pelo segurado para a seguradora assumir o risco. #{('Texto da definicao. ' * 8).strip}",
                  'Sinistro', "Ocorrencia do evento coberto pelo seguro durante a vigencia. #{('Texto da definicao. ' * 8).strip}"]
      glossario = { tipo: :paragrafo, texto: verbetes.join("\n"), itens: verbetes, pagina: 3 }

      de_item = cortar([titulo('3. DEFINICOES', 1, 3), glossario]).select { |trecho| trecho[:metadata][:material_type] == 'item' }

      expect(de_item.map { |trecho| trecho[:text].split("\n\n", 2).last }).to eq(verbetes.each_slice(2).map { |par| par.join("\n") })
    end

    # #3626 — o item cabe inteiro no próprio trecho e a divisa da seção cai no meio dele. O item maior que o teto é outro
    # caso: ele é fatiado, e a fatia que cabe num trecho da seção leva o ponteiro.
    it 'gives an item crossing two pieces of its section no pointer, so the search keeps the whole item', :aggregate_failures do
      longo = "a) #{'O segurado perde o direito se agravar o risco de proposito. ' * 5}".strip
      lista = [abertura, itens[2], longo, itens[3], itens[4]]
      trechos = cortar([titulo('2. PERDA DE DIREITOS', 1, 7), { tipo: :paragrafo, texto: lista.join("\n"), itens: lista, pagina: 7 }],
                       maximo: 500)
      de_secao, de_item = trechos.partition { |trecho| trecho[:metadata][:material_type] == 'secao' }

      cruza = de_item.find { |trecho| trecho[:text].include?('a) O segurado perde') }
      expect(cruza[:text]).to end_with(longo)
      expect(de_secao.pluck(:text)).to all(satisfy { |texto| texto.exclude?(longo) })
      expect(cruza[:metadata]).not_to have_key(:trecho_da_secao)
    end

    it 'carries the opening only inside its paragraph, and never joins a short item to the next opening', :aggregate_failures do
      depois = { tipo: :paragrafo, texto: "Carencia\n#{'A carencia vale da data da contratacao do seguro. ' * 3}".strip,
                 itens: ['Carencia', ('A carencia vale da data da contratacao do seguro. ' * 3).strip], pagina: 8 }
      outra = { tipo: :paragrafo, texto: "Nota\nOutra lista:", itens: ['Nota', 'Outra lista:'], pagina: 8 }
      de_item = cortar([titulo('2. EXCLUSOES', 1, 7), exclusoes, outra, depois]).select { |trecho| trecho[:metadata][:material_type] == 'item' }
      corpos = de_item.map { |trecho| trecho[:text].split("\n\n", 2).last }

      expect(corpos.find { |corpo| corpo.include?('A carencia vale') }).to start_with("Carencia\nA carencia vale")
      expect(corpos).to include('Nota')
    end

    it 'writes the title of a long section that receives a sibling in its text, but not again in its item pieces', :aggregate_failures do
      trechos = cortar([titulo('Definicoes', 1), titulo('Avaria', 2), paragrafo('Dano ao veiculo.'), titulo('Exclusoes', 2), exclusoes])
      item = trechos.find { |trecho| trecho[:metadata][:material_type] == 'item' && trecho[:text].include?(itens[1]) }

      expect(trechos.first[:text]).to include("Avaria\nDano ao veiculo.\n\nExclusoes\n#{abertura}")
      expect(item[:text]).to eq("Exclusoes\n\n#{abertura}\n#{itens[1]}")
      expect(item[:metadata][:trecho_da_secao]).to eq(0)
    end

    it 'does not repeat the title in the item piece of a receiving paragraph with no marked items' do
      corrido = paragrafo(('O segurado perde o direito se agravar o risco de proposito. ' * 12).strip)
      trechos = cortar([titulo('Definicoes', 1), titulo('Avaria', 2), paragrafo('Dano ao veiculo.'), titulo('Perda', 2), corrido])
      item = trechos.find { |trecho| trecho[:metadata][:material_type] == 'item' && trecho[:text].include?('agravar') }

      expect(item[:text]).to eq("Perda\n\n#{corrido[:texto]}")
    end

    it 'gives no item pieces to a short section' do
      curta = { tipo: :paragrafo, texto: itens.first(3).join("\n"), itens: itens.first(3), pagina: 7 }

      expect(cortar([titulo('2. EXCLUSOES', 1), curta]).pluck(:metadata).pluck(:material_type)).to eq(['secao'])
    end
  end

  context 'with a table' do
    let(:fileiras) { (1..40).map { |n| "PLANO ANUAL Dias: #{n * 15} a #{(n * 15) + 14} | % do premio: #{n + 10}%" } }
    let(:tabela) { { tipo: :tabela, texto: fileiras.join("\n"), itens: fileiras, pagina: 31 } }

    it 'splits a long table between whole rows, each one with the header of its columns', :aggregate_failures do
      de_secao = cortar([titulo('5.1 Prazo curto', 1, 31), tabela], maximo: 300)
                 .select { |trecho| trecho[:metadata][:material_type] == 'secao' }

      expect(de_secao.size).to be > 1
      corpos = de_secao.map { |trecho| trecho[:text].split("\n\n", 2).last }
      expect(corpos).to all(satisfy { |corpo| corpo.length <= 300 })
      expect(corpos.flat_map { |corpo| corpo.lines(chomp: true) }).to eq(fileiras)
    end

    it 'gives one piece per row, with the header of each column' do
      de_item = cortar([titulo('5.1 Prazo curto', 1, 31), tabela]).select { |trecho| trecho[:metadata][:material_type] == 'item' }

      expect(de_item.map { |trecho| trecho[:text].split("\n\n", 2).last }).to eq(tabela[:itens])
    end

    it 'keeps the rows of a table that receives a sibling as they are, with the title only in the section text', :aggregate_failures do
      curta = { tipo: :tabela, texto: fileiras.first(3).join("\n"), itens: fileiras.first(3), pagina: 31 }
      trechos = cortar([titulo('Prazos', 1), titulo('Aviso', 2), paragrafo('Leia antes.'), titulo('Prazo curto', 2), curta])
      de_item = trechos.select { |trecho| trecho[:metadata][:material_type] == 'item' }

      expect(trechos.first[:text]).to include("Aviso\nLeia antes.\n\nPrazo curto\n#{fileiras.first}")
      expect(de_item.map { |trecho| trecho[:text] }).to eq(fileiras.first(3).map { |fileira| "Prazo curto\n\n#{fileira}" })
    end

    it 'writes the title of a receiving table that splits at the start of its first part' do
      trechos = cortar([titulo('Prazos', 1), titulo('Aviso', 2), paragrafo('Leia antes.'), titulo('Prazo curto', 2), tabela],
                       maximo: 300)

      expect(trechos.find { |trecho| trecho[:text].include?(fileiras.first) }[:text]).to include("Prazo curto\n#{fileiras.first}")
    end

    it 'points every item to the piece of its section that holds it' do
      trechos = cortar([titulo('5.1 Prazo curto', 1, 31), tabela], maximo: 300)

      expect(trechos.select { |trecho| trecho[:metadata][:material_type] == 'item' }).to all(
        satisfy { |item| trechos[item[:metadata][:trecho_da_secao]][:text].include?(item[:text].split("\n\n", 2).last) }
      )
    end
  end

  # #1431 (PR 2a, #3536) — DOCX, MD e JSON não têm página: o trecho sai sem páginas, em vez de [nil, nil].
  context 'with blocks without a page' do
    let(:lista) { (1..8).map { |n| "Documento numero #{n} que o segurado precisa levar no dia da vistoria do carro." } }
    let(:blocos) do
      [{ tipo: :titulo, nivel: 1, texto: 'Documentos' },
       { tipo: :paragrafo, texto: "Leve:\n#{lista.join("\n")}", itens: ['Leve:', *lista] }]
    end

    it 'leaves the pages out of the section piece and of the item pieces', :aggregate_failures do
      trechos = described_class.new(blocos, documento: 'manual').trechos

      expect(trechos.size).to be > 1
      expect(trechos.pluck(:paginas)).to all(be_nil)
    end
  end

  # PR 2b (#3536) — o grupo de fileiras da planilha é um trecho só, com as linhas dele, e nada da planilha vira item.
  context 'with spreadsheet blocks' do
    let(:fileiras) { (1..4).map { |n| "Plano: Plano #{n} | Valor: #{n}0 | Cobertura: #{'nacional ' * 20}" } }
    let(:grupos) do
      fileiras.each_slice(2).with_index.map do |par, indice|
        { tipo: :tabela, texto: par.join("\n"), itens: par, sozinho: true, sem_item: true, linhas: [2 + (indice * 2), 3 + (indice * 2)] }
      end
    end
    let(:solta) { { tipo: :paragrafo, texto: 'TABELA DE PRECOS - ABRIL/2026', linhas: [1, 1], sem_item: true } }
    let(:trechos) { cortar([titulo('Planos', 1), solta, *grupos]) }

    it 'makes each group a piece of its own, never joined with the next one', :aggregate_failures do
      expect(trechos.map { |trecho| trecho[:text].split("\n\n", 2).last }).to eq([solta[:texto], *grupos.pluck(:texto)])
      expect(trechos.pluck(:metadata).pluck(:material_type)).to all(eq('secao'))
    end

    it 'keeps the spreadsheet lines of each piece' do
      expect(trechos.map { |trecho| trecho[:metadata][:linhas] }).to eq([[1, 1], [2, 3], [4, 5]])
    end

    it 'leaves the lines out of a piece that has none' do
      expect(cortar([titulo('Planos', 1), paragrafo(franquia)]).first[:metadata]).not_to have_key(:linhas)
    end

    it 'does not join a small table into the next one, where it would lose its own title' do
      varejo = { tipo: :tabela, texto: 'Produto: A | Valor: 10', itens: ['Produto: A | Valor: 10'], sozinho: true, sem_item: true, linhas: [2, 2] }
      atacado = { tipo: :tabela, texto: 'Produto: A | Valor: 8', itens: ['Produto: A | Valor: 8'], sozinho: true, sem_item: true, linhas: [5, 5] }
      trechos = cortar([titulo('Precos', 1), titulo('Varejo', 2), varejo, titulo('Atacado', 2), atacado])
      expect(trechos.find { |trecho| trecho[:text].include?('Valor: 10') }[:metadata][:caminho]).to eq(['Condicoes Gerais', 'Precos', 'Varejo'])
    end
  end

  context 'with a budget' do
    let(:blocos) { (1..20).flat_map { |n| [titulo("Secao #{n}", 1), paragrafo(franquia)] } }

    it 'stops as soon as the pieces pass it' do
      expect { cortar(blocos, orcamento: 1000) }.to raise_error(described_class::AcimaDoOrcamento)
    end

    it 'cuts everything when the pieces fit' do
      expect(cortar(blocos, orcamento: 1_000_000).size).to eq(cortar(blocos).size)
    end

    # #3536 — antes, a seção inteira (os trechos dela e os de cada fileira) era montada antes de conferir o orçamento.
    it 'stops at the piece that passes it, without cutting the rest of a long table', :aggregate_failures do
      fileiras = (1..1000).map { |n| "#{'C' * 120}: valor #{n}" }
      allow(Autonomia::Agents::Knowledge::Chunker).to receive(:keywords_for).and_call_original

      expect { cortar([titulo('Precos', 1), { tipo: :tabela, texto: fileiras.join("\n"), itens: fileiras, pagina: 1 }], orcamento: 50_000) }
        .to raise_error(described_class::AcimaDoOrcamento) { |erro| expect(erro.message.to_i).to be <= 50_000 + (described_class::MAXIMO * 2) }
      expect(Autonomia::Agents::Knowledge::Chunker).to have_received(:keywords_for).at_most(fileiras.size / 10).times
    end
  end

  # #3536 — a fileira repetida não pode tirar o trecho da seção da fileira única que vem depois dela.
  it 'links a row that comes after many repeated rows to the piece that holds it', :aggregate_failures do
    fileiras = (['Plano: Ouro | Valor: 90,00 | Rede: nacional ampla'] * 160) + ['Plano: Unico | Valor: 1,00 | Rede: so esta']
    trechos = cortar([titulo('Precos', 1), { tipo: :tabela, texto: fileiras.join("\n"), itens: fileiras, pagina: 1 }])
    unico = trechos.find { |trecho| trecho[:metadata][:material_type] == 'item' && trecho[:text].include?('Unico') }

    expect(trechos[unico[:metadata][:trecho_da_secao]][:text]).to include(fileiras.last)
    expect(trechos.select { |trecho| trecho[:text].end_with?(fileiras.first) && trecho[:metadata][:material_type] == 'item' })
      .to all(satisfy { |item| item[:metadata][:trecho_da_secao].zero? })
  end

  it 'links every row of a table cut in many pieces to the piece of the section that holds it', :aggregate_failures do
    fileiras = (1..300).map { |n| "Plano: P#{n} | Valor: #{n},00 | Rede: regional #{n}" }
    trechos = cortar([titulo('Precos', 1), { tipo: :tabela, texto: fileiras.join("\n"), itens: fileiras, pagina: 1 }])
    itens = trechos.select { |trecho| trecho[:metadata][:material_type] == 'item' }

    expect(itens.size).to eq(300)
    expect(itens).to all(satisfy { |item| trechos[item[:metadata][:trecho_da_secao]][:text].include?(item[:text].split("\n\n", 2).last) })
  end

  # #3543 — no site lido inteiro, cada página é uma seção de topo cujos blocos levam o endereço dela.
  describe 'site with one section per page' do
    def pagina(nome, texto, endereco)
      [{ tipo: :titulo, nivel: 0, texto: nome, endereco: endereco }, { tipo: :paragrafo, texto: texto, endereco: endereco }]
    end

    it 'puts the address of the page in each passage, and a small page does not join the next one' do
      blocos = pagina('Planos', 'Bolo de cenoura: R$ 40.', 'https://loja.com.br/planos') +
               pagina('contato', 'WhatsApp 11 99999-0000.', 'https://loja.com.br/contato')

      trechos = described_class.new(blocos, documento: 'loja.com.br').trechos

      expect(trechos.map { |trecho| trecho.dig(:metadata, :endereco) })
        .to eq(%w[https://loja.com.br/planos https://loja.com.br/contato])
      expect(trechos.first[:text]).to eq("loja.com.br › Planos\n\nBolo de cenoura: R$ 40.")
    end

    it 'gives no address to a document that is not a site' do
      trechos = described_class.new([{ tipo: :paragrafo, texto: 'Texto.' }], documento: 'manual').trechos

      expect(trechos.first[:metadata]).not_to have_key(:endereco)
    end
  end

  # #3626 — o teto conta o trecho inteiro (caminho, títulos e corpo), e é o mesmo número que o prompt entrega: nada do fim
  # do trecho some no prompt.
  context 'with the cap of the whole piece' do
    let(:teto) { described_class::MAXIMO }
    let(:clausulas) { (1..9).map { |n| paragrafo("Clausula #{n}. #{'O segurado cumpre a regra desta clausula do contrato. ' * 5}".strip) } }

    it 'is the size the prompt delivers' do
      expect(Autonomia::Agents::PromptBuilder::SNIPPET_MAX_CHARS).to eq(teto)
    end

    it 'keeps a section at the limit, with a long path and the title of a joined sibling, within the cap', :aggregate_failures do
      trechos = cortar([titulo('CONDICOES ESPECIAIS DA COBERTURA DE DANOS ELETRICOS E OUTROS RISCOS', 1),
                        titulo('Aviso', 2), paragrafo('Leia antes de contratar.'),
                        titulo('Regras de indenizacao para equipamentos eletronicos da residencia segurada', 2), *clausulas])

      expect(trechos.pluck(:text)).to all(satisfy { |texto| texto.length <= teto })
      expect(trechos.pluck(:text).join("\n").split.uniq).to include(*clausulas.pluck(:texto).flat_map(&:split).uniq)
      expect(trechos.find { |trecho| trecho[:text].include?('Clausula 1.') }[:text]).to include("Aviso\nLeia antes de contratar.")
    end

    it 'cuts the start of an absurd path, never the body', :aggregate_failures do
      corpo = 'Frase do corpo que fica inteira. ' * 60
      trechos = cortar([titulo("Titulo #{'muito ' * 600}longo da secao", 1), paragrafo(corpo)])
      rotulos, corpos = trechos.map { |trecho| trecho[:text].split("\n\n", 2) }.transpose

      expect(trechos.pluck(:text)).to all(satisfy { |texto| texto.length <= teto })
      expect(rotulos).to all(start_with(described_class::CORTADO).and(end_with('longo da secao')))
      expect(corpos).to all(satisfy { |texto| texto.length >= 1 })
      expect(corpos.join(' ').split).to eq(corpo.split)
    end

    it 'slices a row longer than the cap, keeping every word and the pointer of each piece of item', :aggregate_failures do
      gigante = "Produto: Kit completo | Descricao: #{'peca de reposicao original com garantia ' * 60}| Valor: 9,00"
      fileiras = [gigante, 'Produto: Filtro | Descricao: filtro de ar | Valor: 1,00']
      trechos = cortar([titulo('Precos', 1), { tipo: :tabela, texto: fileiras.join("\n"), itens: fileiras, pagina: 1 }])
      de_secao = trechos.select { |trecho| trecho[:metadata][:material_type] == 'secao' }

      expect(trechos.pluck(:text)).to all(satisfy { |texto| texto.length <= teto })
      expect(de_secao.map { |trecho| trecho[:text].delete_prefix("Condicoes Gerais › Precos\n\n") }.join(' ').split)
        .to eq(fileiras.join(' ').split)
      expect(trechos.select { |trecho| trecho[:metadata][:material_type] == 'item' }).to all(
        satisfy { |item| trechos[item[:metadata][:trecho_da_secao]][:text].include?(item[:text].split("\n\n", 2).last) }
      )
    end
  end
end
