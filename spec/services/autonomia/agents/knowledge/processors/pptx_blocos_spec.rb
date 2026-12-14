require 'rails_helper'

# #1431 (PR 2a, #3536) — a apresentação da base é lida slide a slide: 1 slide = 1 seção, com o título do slide (o
# espaço reservado de título), os parágrafos de cada caixa de texto como itens, a tabela com o cabeçalho marcado de cada coluna
# e as notas do apresentador; a ordem é a da apresentação (presentation.xml), e o número do slide vai como página. Só com
# a flag rag_corte_formatos; o texto devolvido é o de antes. Arquivo .pptx de verdade, montado em memória.
RSpec.describe Autonomia::Agents::Knowledge::Processors::Pptx do
  let(:account) { create(:account) }
  let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: {}) }
  let(:arquivos) { {} }
  let(:file) { anexo_de_teste(montar_pptx(arquivos)) }
  let(:fonte) do
    Struct.new(:id, :reference, :source_type, :file, :account, :agent, :blocos, :paginas_de_fora, keyword_init: true)
          .new(reference: 'deck.pptx', source_type: 'pptx', file: file, account: account, agent: agente)
  end

  def montar_pptx(entradas)
    tmp = Tempfile.new(['fixture', '.pptx'])
    tmp.close
    Zip::File.open(tmp.path, Zip::File::CREATE) do |zip|
      entradas.each { |nome, conteudo| zip.get_output_stream(nome) { |out| out.write(conteudo) } }
    end
    File.binread(tmp.path).tap { tmp.unlink }
  end

  def espacos
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" ' \
      'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" ' \
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" ' \
      'xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006"'
  end

  def paragrafos(*textos)
    textos.map { |texto| "<a:p><a:r><a:t>#{texto}</a:t></a:r></a:p>" }.join
  end

  def caixa(*textos, reservado: nil)
    ph = reservado ? "<p:nvSpPr><p:nvPr><p:ph type=\"#{reservado}\"/></p:nvPr></p:nvSpPr>" : ''
    "<p:sp>#{ph}<p:txBody>#{paragrafos(*textos)}</p:txBody></p:sp>"
  end

  def tabela(*linhas, cabecalho: true)
    propriedades = cabecalho ? '<a:tblPr firstRow="1"/>' : ''
    corpo = linhas.map { |linha| "<a:tr>#{linha.map { |texto| "<a:tc><a:txBody>#{paragrafos(texto)}</a:txBody></a:tc>" }.join}</a:tr>" }
    "<p:graphicFrame><a:graphic><a:graphicData><a:tbl>#{propriedades}#{corpo.join}</a:tbl></a:graphicData></a:graphic></p:graphicFrame>"
  end

  def slide(*formas)
    %(<?xml version="1.0"?><p:sld #{espacos}><p:cSld><p:spTree>#{formas.join}</p:spTree></p:cSld></p:sld>)
  end

  def notas(texto)
    %(<?xml version="1.0"?><p:notes #{espacos}><p:cSld><p:spTree>#{caixa('1', reservado: 'sldNum')}) +
      %(#{caixa(texto, reservado: 'body')}</p:spTree></p:cSld></p:notes>)
  end

  def relacoes(*pares)
    corpo = pares.map { |id, tipo, alvo| %(<Relationship Id="#{id}" Type="http://x/relationships/#{tipo}" Target="#{alvo}"/>) }
    %(<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">#{corpo.join}</Relationships>)
  end

  def apresentacao(*ids)
    lista = ids.each_with_index.map { |id, indice| %(<p:sldId id="#{256 + indice}" r:id="#{id}"/>) }.join
    %(<?xml version="1.0"?><p:presentation #{espacos}><p:sldIdLst>#{lista}</p:sldIdLst></p:presentation>)
  end

  def blocos
    described_class.new(fonte).extract
    fonte.blocos
  end

  context 'with the flag on' do
    before { account.enable_features!('rag_corte_formatos') }

    context 'with a title, a text box with bullets, a table and notes' do
      let(:arquivos) do
        { 'ppt/slides/slide1.xml' => slide(caixa('Planos', reservado: 'title'), caixa('Bronze ate 30 dias', 'Prata ate 90 dias'),
                                           tabela(%w[Plano Preco], ['Ouro', 'R$ 90'])),
          'ppt/slides/_rels/slide1.xml.rels' => relacoes(['rId2', 'notesSlide', '../notesSlides/notesSlide1.xml']),
          'ppt/notesSlides/notesSlide1.xml' => notas('O Ouro cobre esporte radical.') }
      end

      it 'reads the slide as one section, with the slide number as the page' do
        expect(blocos).to eq(
          [{ tipo: :titulo, nivel: 1, texto: 'Planos', pagina: 1 },
           { tipo: :paragrafo, texto: "Bronze ate 30 dias\nPrata ate 90 dias", itens: ['Bronze ate 30 dias', 'Prata ate 90 dias'], pagina: 1 },
           { tipo: :tabela, texto: 'Plano: Ouro | Preco: R$ 90', itens: ['Plano: Ouro | Preco: R$ 90'], pagina: 1 },
           { tipo: :paragrafo, texto: 'O Ouro cobre esporte radical.', itens: ['O Ouro cobre esporte radical.'], pagina: 1 }]
        )
      end
    end

    # #3536 — o orçamento nasce da apresentação inteira: as notas do 1º slide não estouram antes de o 2º contar.
    context 'with long notes on the first slide and a longer second slide' do
      let(:arquivos) do
        { 'ppt/slides/slide1.xml' => slide(caixa('a' * 10)),
          'ppt/slides/_rels/slide1.xml.rels' => relacoes(['rId2', 'notesSlide', '../notesSlides/notesSlide1.xml']),
          'ppt/notesSlides/notesSlide1.xml' => notas('n' * 200_001),
          'ppt/slides/slide2.xml' => slide(caixa('b' * 20_000)) }
      end

      it 'keeps the notes in the blocks and the text as with the flag off', :aggregate_failures do
        expect(blocos.pluck(:texto)).to include('n' * 200_001)
        texto = described_class.new(fonte).extract
        account.disable_features!('rag_corte_formatos')
        expect(described_class.new(fonte).extract).to eq(texto)
      end
    end

    context 'with a cell merged down over the next row' do
      let(:vazia) { '<a:tc><a:txBody><a:p><a:r><a:t></a:t></a:r></a:p></a:txBody></a:tc>' }
      let(:mesclada) { '<a:tc vMerge="1"><a:txBody><a:p/></a:txBody></a:tc>' }
      let(:arquivos) { { 'ppt/slides/slide1.xml' => slide(tabela(%w[Plano Rede], %w[Ouro Nacional], ['', 'Regional']).sub(vazia, mesclada)) } }

      it 'repeats the merged value on every row it covers' do
        expect(blocos.find { |bloco| bloco[:tipo] == :tabela }[:itens]).to eq(['Plano: Ouro | Rede: Nacional', 'Plano: Ouro | Rede: Regional'])
      end
    end

    context 'with a table not marked as having a header row' do
      let(:arquivos) { { 'ppt/slides/slide1.xml' => slide(tabela(['Franquia', 'R$ 500'], ['Vidros', 'R$ 200'], cabecalho: false)) } }

      it 'keeps every row without labels taken from the first one' do
        expect(blocos.find { |bloco| bloco[:tipo] == :tabela }[:itens]).to eq(['Franquia | R$ 500', 'Vidros | R$ 200'])
      end
    end

    context 'with a slide without a title' do
      let(:arquivos) { { 'ppt/slides/slide1.xml' => slide(caixa('So texto')) } }

      it 'names the section by the slide number' do
        expect(blocos.first).to eq({ tipo: :titulo, nivel: 1, texto: 'Slide 1', pagina: 1 })
      end
    end

    context 'with the order of the presentation different from the file names' do
      let(:arquivos) do
        { 'ppt/presentation.xml' => apresentacao('rId8', 'rId7'),
          'ppt/_rels/presentation.xml.rels' => relacoes(%w[rId7 slide slides/slide1.xml], %w[rId8 slide slides/slide2.xml]),
          'ppt/slides/slide1.xml' => slide(caixa('Contato', reservado: 'title'), caixa('0800 123')),
          'ppt/slides/slide2.xml' => slide(caixa('Capa', reservado: 'ctrTitle'), caixa('Seguro Viagem')) }
      end

      it 'follows the order of the presentation', :aggregate_failures do
        titulos = blocos.select { |bloco| bloco[:tipo] == :titulo }
        expect(titulos.pluck(:texto, :pagina)).to eq([['Capa', 1], ['Contato', 2]])
      end
    end

    # #3540 — lido só o começo (os arquivos 1 e 2), os blocos trazem os dois, na ordem da apresentação, mesmo com o slide de
    # fora listado antes deles.
    context 'with the presentation read in part and a left-out slide listed first' do
      let(:arquivos) do
        { 'ppt/presentation.xml' => apresentacao('rId9', 'rId7', 'rId8'),
          'ppt/_rels/presentation.xml.rels' => relacoes(%w[rId7 slide slides/slide1.xml], %w[rId8 slide slides/slide2.xml],
                                                        %w[rId9 slide slides/slide3.xml]),
          'ppt/slides/slide1.xml' => slide(caixa('Planos', reservado: 'title')),
          'ppt/slides/slide2.xml' => slide(caixa('Contato', reservado: 'title')),
          'ppt/slides/slide3.xml' => slide(caixa("Capa #{'x' * 200}", reservado: 'title')) }
      end

      before { stub_const('Autonomia::Agents::Knowledge::Processors::Base::MAX_CARACTERES', 100) }

      it 'gives the blocks of every slide read', :aggregate_failures do
        expect(blocos.select { |bloco| bloco[:tipo] == :titulo }.pluck(:texto)).to eq(%w[Planos Contato])
        expect(fonte.paginas_de_fora).to include('texto_alem_do_teto' => 1, 'paginas_total' => 3)
      end
    end

    it 'returns the same text as before' do
      fonte.file = anexo_de_teste(montar_pptx('ppt/slides/slide1.xml' => slide(caixa('Planos', reservado: 'title'), caixa('Bronze'))))
      expect(described_class.new(fonte).extract).to eq("Slide 1:\nPlanos\nBronze")
    end

    context 'with the same slide listed many times' do
      let(:arquivos) do
        { 'ppt/presentation.xml' => apresentacao(*Array.new(50, 'rId7')),
          'ppt/_rels/presentation.xml.rels' => relacoes(%w[rId7 slide slides/slide1.xml]),
          'ppt/slides/slide1.xml' => slide(caixa('Planos', reservado: 'title')) }
      end

      it 'reads the slide once' do
        expect(blocos).to eq([{ tipo: :titulo, nivel: 1, texto: 'Planos', pagina: 1 }])
      end
    end

    context 'with notes pointing outside the notes folder' do
      let(:arquivos) do
        { 'ppt/slides/slide1.xml' => slide(caixa('Planos', reservado: 'title')),
          'ppt/slides/slide2.xml' => slide(caixa('Contato', reservado: 'title')),
          'ppt/slides/_rels/slide1.xml.rels' => relacoes(%w[rId2 notesSlide slide2.xml]) }
      end

      it 'leaves them out' do
        expect(blocos.count { |bloco| bloco[:texto] == 'Contato' }).to eq(1)
      end
    end

    context 'with a shape inside alternate content, a one-row table and the same footer on every slide' do
      let(:arquivos) do
        alternativa = "<mc:AlternateContent><mc:Choice Requires=\"x\">#{caixa('Dentro')}</mc:Choice>" \
                      "<mc:Fallback>#{caixa('Dentro')}</mc:Fallback></mc:AlternateContent>"
        { 'ppt/slides/slide1.xml' => slide(caixa('Planos', reservado: 'title'), alternativa, tabela(%w[Telefone 0800]),
                                           caixa('Fone 0800 123', reservado: 'ftr')),
          'ppt/slides/slide2.xml' => slide(caixa('Contato', reservado: 'title'), caixa('Fone 0800 123', reservado: 'ftr')) }
      end

      it 'reads the shape once, the row as a paragraph and the footer once' do
        expect(blocos.reject { |bloco| bloco[:tipo] == :titulo }.pluck(:texto)).to eq(['Dentro', 'Telefone | 0800', 'Fone 0800 123'])
      end
    end

    context 'with a slide title longer than the limit' do
      let(:titulo) { 'a' * 301 }
      let(:arquivos) { { 'ppt/slides/slide1.xml' => slide(caixa(titulo, reservado: 'title'), caixa('Texto')) } }

      it 'names the section by the slide number and keeps the long title in the body' do
        expect(blocos.first(2)).to eq([{ tipo: :titulo, nivel: 1, texto: 'Slide 1', pagina: 1 },
                                       { tipo: :paragrafo, texto: titulo, itens: [titulo], pagina: 1 }])
      end
    end

    # As notas cabem sozinhas no teto, mas não no que sobra dele depois do slide e das relações: ficam de fora.
    context 'with notes that do not fit in what is left of the cap' do
      let(:arquivos) do
        { 'ppt/slides/slide1.xml' => slide(caixa('Planos', reservado: 'title'), caixa('Ouro')),
          'ppt/slides/_rels/slide1.xml.rels' => relacoes(['rId2', 'notesSlide', '../notesSlides/notesSlide1.xml']),
          'ppt/notesSlides/notesSlide1.xml' => notas('O Ouro cobre esporte radical.') }
      end
      let(:teto) { arquivos['ppt/slides/slide1.xml'].bytesize + arquivos['ppt/slides/_rels/slide1.xml.rels'].bytesize }

      before { stub_const('Autonomia::Agents::Knowledge::Processors::Pptx::MAX_DECOMPRESSED_BYTES', teto) }

      it 'reads the slide without the notes', :aggregate_failures do
        expect(arquivos['ppt/notesSlides/notesSlide1.xml'].bytesize).to be < teto
        expect(blocos).to eq([{ tipo: :titulo, nivel: 1, texto: 'Planos', pagina: 1 },
                              { tipo: :paragrafo, texto: 'Ouro', itens: ['Ouro'], pagina: 1 }])
      end
    end

    context 'with a rich file' do
      let(:arquivos) do
        { 'ppt/presentation.xml' => apresentacao('rId8', 'rId7'),
          'ppt/_rels/presentation.xml.rels' => relacoes(%w[rId7 slide slides/slide1.xml], %w[rId8 slide slides/slide2.xml]),
          'ppt/slides/slide1.xml' => slide(caixa('Planos', reservado: 'title'), caixa('Bronze', 'Prata'),
                                           tabela(%w[Plano Preco], ['Ouro', 'R$ 90']), caixa('7', reservado: 'sldNum')),
          'ppt/slides/slide2.xml' => slide(caixa('Capa', reservado: 'ctrTitle'), caixa('Rodape', reservado: 'ftr')),
          'ppt/slides/_rels/slide1.xml.rels' => relacoes(['rId2', 'notesSlide', '../notesSlides/notesSlide1.xml']),
          'ppt/notesSlides/notesSlide1.xml' => notas('O Ouro cobre esporte radical.') }
      end

      it 'returns the same text as with the flag off' do
        ligado = described_class.new(fonte).extract
        account.disable_features!('rag_corte_formatos')
        expect(described_class.new(fonte).extract).to eq(ligado)
      end
    end
  end

  context 'with the flag off' do
    let(:arquivos) { { 'ppt/slides/slide1.xml' => slide(caixa('Planos', reservado: 'title')) } }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end

  context 'with only the PDF flag on (rag_corte_por_estrutura)' do
    let(:arquivos) { { 'ppt/slides/slide1.xml' => slide(caixa('Planos', reservado: 'title')) } }

    before { account.enable_features!('rag_corte_por_estrutura') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end

  context 'with the flag on but the platform guide (system_key)' do
    let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: { 'system_key' => 'guia' }) }
    let(:arquivos) { { 'ppt/slides/slide1.xml' => slide(caixa('Planos', reservado: 'title')) } }

    before { account.enable_features!('rag_corte_formatos') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end

  context 'with the flag on but no agent (a file sent in the chat)' do
    let(:agente) { nil }
    let(:arquivos) { { 'ppt/slides/slide1.xml' => slide(caixa('Planos', reservado: 'title')) } }

    before { account.enable_features!('rag_corte_formatos') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end
end
