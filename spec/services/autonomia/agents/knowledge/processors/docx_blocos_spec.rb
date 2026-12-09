require 'rails_helper'

# #1431 (PR 2a, #3536) — com a flag rag_corte_formatos, o DOCX da base entrega os blocos pela estrutura do Word: o
# título pelo nível de tópico do estilo (o mesmo que monta o sumário do Word, em qualquer idioma), a lista pela numeração
# do parágrafo, a tabela com o cabeçalho de cada coluna. O texto devolvido continua o de antes. Arquivo .docx de verdade,
# montado em memória.
RSpec.describe Autonomia::Agents::Knowledge::Processors::Docx do
  let(:account) { create(:account) }
  let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: {}) }
  let(:file) { double('attachment', attached?: true, download: docx) } # rubocop:disable RSpec/VerifiedDoubles
  let(:fonte) do
    Struct.new(:reference, :source_type, :file, :account, :agent, :blocos, keyword_init: true)
          .new(reference: 'manual.docx', source_type: 'docx', file: file, account: account, agent: agente)
  end
  let(:estilos) { nil }
  let(:corpo) { '' }
  let(:docx) { montar_docx(corpo, estilos) }

  def montar_docx(corpo, estilos)
    w = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"'
    mc = 'xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006"'
    arquivos = { 'word/document.xml' => %(<?xml version="1.0"?><w:document #{w} #{mc}><w:body>#{corpo}</w:body></w:document>) }
    arquivos['word/styles.xml'] = %(<?xml version="1.0"?><w:styles #{w}>#{estilos}</w:styles>) if estilos
    tmp = Tempfile.new(['fixture', '.docx'])
    tmp.close
    Zip::File.open(tmp.path, Zip::File::CREATE) do |zip|
      arquivos.each { |nome, xml| zip.get_output_stream(nome) { |out| out.write(xml) } }
    end
    File.binread(tmp.path).tap { tmp.unlink }
  end

  def para(texto, estilo: nil, lista: false)
    propriedades = [("<w:pStyle w:val=\"#{estilo}\"/>" if estilo),
                    ('<w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr>' if lista)].compact.join
    "<w:p><w:pPr>#{propriedades}</w:pPr><w:r><w:t xml:space=\"preserve\">#{texto}</w:t></w:r></w:p>"
  end

  def celula(texto)
    "<w:tc>#{para(texto)}</w:tc>"
  end

  def linha(*textos)
    "<w:tr>#{textos.map { |texto| celula(texto) }.join}</w:tr>"
  end

  def linha_de_cabecalho(*textos)
    "<w:tr><w:trPr><w:tblHeader/></w:trPr>#{textos.map { |texto| celula(texto) }.join}</w:tr>"
  end

  def linha_em_negrito(*textos)
    celulas = textos.map { |texto| "<w:tc><w:p><w:r><w:rPr><w:b/></w:rPr><w:t>#{texto}</w:t></w:r></w:p></w:tc>" }
    "<w:tr>#{celulas.join}</w:tr>"
  end

  def estilo(id, nome, nivel: nil, lista: false)
    propriedades = [("<w:outlineLvl w:val=\"#{nivel}\"/>" if nivel),
                    ('<w:numPr><w:numId w:val="3"/></w:numPr>' if lista)].compact.join
    %(<w:style w:type="paragraph" w:styleId="#{id}"><w:name w:val="#{nome}"/><w:pPr>#{propriedades}</w:pPr></w:style>)
  end

  def blocos
    described_class.new(fonte).extract
    fonte.blocos
  end

  context 'with the flag on' do
    before { account.enable_features!('rag_corte_formatos') }

    context 'with Word headings' do
      let(:corpo) do
        para('Manual do Cliente', estilo: 'Title') + para('Coberturas', estilo: 'Heading1') +
          para('O seguro cobre colisao e roubo.') + para('Franquia', estilo: 'Heading2') + para('A franquia e de 10%.')
      end

      it 'reads the level of each title from the Word style, and the paragraphs under it' do
        expect(blocos).to eq([{ tipo: :titulo, nivel: 0, texto: 'Manual do Cliente' },
                              { tipo: :titulo, nivel: 1, texto: 'Coberturas' },
                              { tipo: :paragrafo, texto: 'O seguro cobre colisao e roubo.' },
                              { tipo: :titulo, nivel: 2, texto: 'Franquia' },
                              { tipo: :paragrafo, texto: 'A franquia e de 10%.' }])
      end
    end

    # O Word em português grava o estilo com outro id ("Ttulo1"); o nível de tópico do styles.xml é o que vale.
    context 'with a heading style whose id is not in English' do
      let(:estilos) { estilo('Ttulo1', 'heading 1', nivel: 0) + estilo('Ttulo2', 'heading 2', nivel: 1) }
      let(:corpo) { para('Planos', estilo: 'Ttulo1') + para('Plano Ouro', estilo: 'Ttulo2') + para('Cobre ate R$ 100 mil.') }

      it 'reads the level from the outline level of the style' do
        expect(blocos.first(2)).to eq([{ tipo: :titulo, nivel: 1, texto: 'Planos' }, { tipo: :titulo, nivel: 2, texto: 'Plano Ouro' }])
      end
    end

    context 'with a list after its opening line' do
      let(:corpo) do
        para('Documentos', estilo: 'Heading1') + para('Leve estes documentos:') +
          para('RG ou CNH', lista: true) + para('Comprovante de residencia', lista: true) + para('Fim da lista.')
      end

      it 'keeps the list as one paragraph with one item per entry, opened by the line before it', :aggregate_failures do
        lista = blocos[1]
        expect(lista[:itens]).to eq(['Leve estes documentos:', 'RG ou CNH', 'Comprovante de residencia'])
        expect(lista[:texto]).to eq("Leve estes documentos:\nRG ou CNH\nComprovante de residencia")
        expect(blocos.last).to eq({ tipo: :paragrafo, texto: 'Fim da lista.' })
      end
    end

    context 'with a list style' do
      let(:estilos) { estilo('ListBullet', 'List Bullet', lista: true) }
      let(:corpo) { para('Bronze', estilo: 'ListBullet') + para('Prata', estilo: 'ListBullet') }

      it 'reads the numbering of the style as a list' do
        expect(blocos).to eq([{ tipo: :paragrafo, texto: "Bronze\nPrata", itens: %w[Bronze Prata] }])
      end
    end

    context 'with a table whose header row is marked to repeat' do
      let(:corpo) { "<w:tbl>#{linha_de_cabecalho('Plano', 'Preco')}#{linha('Ouro', 'R$ 90')}#{linha('Prata', '')}</w:tbl>" }

      it 'puts the header of each column on every row, and leaves the empty cell out' do
        expect(blocos).to eq([{ tipo: :tabela, texto: "Plano: Ouro | Preco: R$ 90\nPlano: Prata",
                                itens: ['Plano: Ouro | Preco: R$ 90', 'Plano: Prata'] }])
      end
    end

    context 'with a row marked to repeat but switched off' do
      let(:corpo) do
        "<w:tbl><w:tr><w:trPr><w:tblHeader w:val=\"0\"/></w:trPr>#{celula('Ouro')}#{celula('100')}</w:tr>#{linha('Prata', '90')}</w:tbl>"
      end

      it 'reads it as a row of data' do
        expect(blocos.first[:itens]).to eq(['Ouro | 100', 'Prata | 90'])
      end
    end

    context 'with a cell merged down over the next row' do
      let(:corpo) do
        "<w:tbl>#{linha_de_cabecalho('Plano', 'Rede')}" \
          "<w:tr><w:tc><w:tcPr><w:vMerge w:val=\"restart\"/></w:tcPr>#{para('Ouro')}</w:tc>#{celula('Nacional')}</w:tr>" \
          "<w:tr><w:tc><w:tcPr><w:vMerge/></w:tcPr>#{para('')}</w:tc>#{celula('Regional')}</w:tr></w:tbl>"
      end

      it 'repeats the merged value on every row it covers' do
        expect(blocos.first[:itens]).to eq(['Plano: Ouro | Rede: Nacional', 'Plano: Ouro | Rede: Regional'])
      end
    end

    context 'with a bold first row' do
      let(:corpo) { "<w:tbl>#{linha_em_negrito('Plano', 'Preco')}#{linha('Ouro', 'R$ 90')}</w:tbl>" }

      it 'takes the bold row as the header' do
        expect(blocos.first[:itens]).to eq(['Plano: Ouro | Preco: R$ 90'])
      end
    end

    context 'with a table style that formats its first row' do
      let(:estilos) do
        '<w:style w:type="table" w:styleId="Grade4"><w:name w:val="Grid Table 4"/><w:tblStylePr w:type="firstRow"/></w:style>'
      end
      let(:corpo) do
        '<w:tbl><w:tblPr><w:tblStyle w:val="Grade4"/><w:tblLook w:val="04A0"/></w:tblPr>' \
          "#{linha('Plano', 'Preco')}#{linha('Ouro', 'R$ 90')}</w:tbl>"
      end

      it 'takes the first row as the header' do
        expect(blocos.first[:itens]).to eq(['Plano: Ouro | Preco: R$ 90'])
      end
    end

    context 'with a key and value table, no header' do
      let(:corpo) { "<w:tbl>#{linha('Franquia', 'R$ 500')}#{linha('Vidros', 'R$ 200')}</w:tbl>" }

      it 'keeps every row without labels taken from the first one' do
        expect(blocos.first[:itens]).to eq(['Franquia | R$ 500', 'Vidros | R$ 200'])
      end
    end

    context 'with a one-row table' do
      let(:corpo) { "<w:tbl>#{linha('Cobre', 'Sim', 'Sim')}</w:tbl>" }

      it 'is a paragraph that keeps repeated values' do
        expect(blocos).to eq([{ tipo: :paragrafo, texto: 'Cobre | Sim | Sim' }])
      end
    end

    context 'with a merged header cell' do
      let(:corpo) do
        mesclada = "<w:tc><w:tcPr><w:gridSpan w:val=\"2\"/></w:tcPr>#{para('Franquia')}</w:tc>"
        "<w:tbl><w:tr><w:trPr><w:tblHeader/></w:trPr>#{mesclada}#{celula('Plano')}</w:tr>#{linha('Casco', '10%', 'Ouro')}</w:tbl>"
      end

      it 'gives the merged title to every column under it' do
        expect(blocos.first[:itens]).to eq(['Franquia: Casco | Franquia: 10% | Plano: Ouro'])
      end
    end

    context 'with a merged cell wider than Word allows' do
      let(:corpo) do
        larga = "<w:tc><w:tcPr><w:gridSpan w:val=\"100000000\"/></w:tcPr>#{para('Franquia')}</w:tc>"
        "<w:tbl><w:tr><w:trPr><w:tblHeader/></w:trPr>#{larga}</w:tr>#{linha('Casco')}</w:tbl>"
      end

      it 'caps the width instead of building a column per declared cell' do
        expect(blocos.first[:itens]).to eq(['Franquia: Casco'])
      end
    end

    context 'with a heading style turned into body text on the paragraph' do
      let(:corpo) do
        '<w:p><w:pPr><w:pStyle w:val="Heading2"/><w:outlineLvl w:val="9"/></w:pPr><w:r><w:t>Nota</w:t></w:r></w:p>'
      end

      it 'keeps the paragraph as text' do
        expect(blocos).to eq([{ tipo: :paragrafo, texto: 'Nota' }])
      end
    end

    context 'with tabs, line breaks and a text box' do
      let(:corpo) do
        '<w:p><w:r><w:t>Codigo</w:t><w:tab/><w:t>1234</w:t><w:br/><w:t>Fone 0800</w:t></w:r>' \
          '<mc:AlternateContent><mc:Choice><w:r><w:t> Aviso</w:t></w:r></mc:Choice>' \
          '<mc:Fallback><w:r><w:t> Aviso</w:t></w:r></mc:Fallback></mc:AlternateContent></w:p>'
      end

      it 'keeps the words apart and reads the text box once' do
        expect(blocos).to eq([{ tipo: :paragrafo, texto: "Codigo 1234\nFone 0800 Aviso" }])
      end
    end

    context 'with a row and a cell inside content controls' do
      let(:corpo) do
        "<w:tbl>#{linha_de_cabecalho('Plano', 'Preco')}<w:sdt><w:sdtContent>#{linha('Ouro', 'R$ 90')}</w:sdtContent></w:sdt>" \
          "<w:tr>#{celula('Prata')}<w:sdt><w:sdtContent>#{celula('R$ 50')}</w:sdtContent></w:sdt></w:tr></w:tbl>"
      end

      it 'reads them as rows and cells' do
        expect(blocos.first[:itens]).to eq(['Plano: Ouro | Preco: R$ 90', 'Plano: Prata | Preco: R$ 50'])
      end
    end

    context 'with a styles part bigger than what is left of the cap' do
      let(:estilos) { estilo('Ttulo1', 'heading 1', nivel: 0) + ('<!-- folga -->' * 200) }
      let(:corpo) { para('Planos', estilo: 'Heading1') + para('Texto.') }

      before { stub_const('Autonomia::Agents::Knowledge::Processors::Docx::MAX_DECOMPRESSED_BYTES', 1500) }

      it 'reads the document without the styles instead of failing' do
        expect(blocos.first).to eq({ tipo: :titulo, nivel: 1, texto: 'Planos' })
      end
    end

    context 'with a heading longer than the limit' do
      let(:corpo) { para('a' * 301, estilo: 'Heading1') + para('Texto.') }

      it 'reads it as a paragraph' do
        expect(blocos.first).to eq({ tipo: :paragrafo, texto: 'a' * 301 })
      end
    end

    context 'with heading levels beyond what Word has' do
      let(:corpo) { para('Fundo', estilo: 'Heading3000') + para('Texto.') }

      it 'keeps the title at the deepest level' do
        expect(blocos.first).to eq({ tipo: :titulo, nivel: 9, texto: 'Fundo' })
      end
    end

    context 'with a column title longer than the limit' do
      let(:titulo) { 'T' * 121 }
      let(:corpo) { "<w:tbl>#{linha_de_cabecalho(titulo, 'Preco')}#{linha('Ouro', 'R$ 90')}</w:tbl>" }

      it 'leaves the rows without labels, the header row first' do
        expect(blocos.first[:itens]).to eq(["#{titulo} | Preco", 'Ouro | R$ 90'])
      end
    end

    # #3536 — a célula enorme do cabeçalho mesclada em várias colunas virava uma cópia por coluna antes do teto.
    context 'with a column title longer than the limit merged over many columns' do
      let(:titulo) { 'T' * 10_000 }
      let(:corpo) do
        mesclada = "<w:tc><w:tcPr><w:gridSpan w:val=\"63\"/></w:tcPr>#{para(titulo)}</w:tc>"
        "<w:tbl><w:tr><w:trPr><w:tblHeader/></w:trPr>#{mesclada}</w:tr>#{linha('Ouro', 'R$ 90')}</w:tbl>"
      end

      it 'writes the title once, in the first row without labels', :aggregate_failures do
        expect(blocos.first[:itens]).to eq([titulo, 'Ouro | R$ 90'])
        expect(blocos.first[:texto].length).to be < titulo.length + 100
      end
    end

    context 'with a rich file' do
      let(:estilos) { estilo('ListBullet', 'List Bullet', lista: true) }
      let(:corpo) do
        para('Planos', estilo: 'Heading1') + para('Leve:') + para('RG', estilo: 'ListBullet') + para('CPF', lista: true) +
          "<w:tbl>#{linha_de_cabecalho('Plano', 'Preco')}#{linha('Ouro', 'R$ 90')}</w:tbl>" \
          "<w:tbl>#{linha('Franquia', 'R$ 500')}#{linha('Vidros', 'R$ 200')}</w:tbl>" \
          '<w:p><w:r><w:t>Fone</w:t><w:tab/><w:t>0800</w:t></w:r></w:p>'
      end

      it 'returns the same text as with the flag off' do
        ligado = described_class.new(fonte).extract
        account.disable_features!('rag_corte_formatos')
        expect(described_class.new(fonte).extract).to eq(ligado)
      end
    end
  end

  context 'with the flag off' do
    let(:corpo) { para('Coberturas', estilo: 'Heading1') + para('Texto.') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end

  context 'with only the PDF flag on (rag_corte_por_estrutura)' do
    let(:corpo) { para('Coberturas', estilo: 'Heading1') + para('Texto.') }

    before { account.enable_features!('rag_corte_por_estrutura') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end

  context 'with the flag on but an agent the platform keeps (Lia)' do
    let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: true, config: {}) }
    let(:corpo) { para('Coberturas', estilo: 'Heading1') + para('Texto.') }

    before { account.enable_features!('rag_corte_formatos') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end

  context 'with the flag on but the platform guide (system_key)' do
    let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: { 'system_key' => 'guia' }) }
    let(:corpo) { para('Coberturas', estilo: 'Heading1') + para('Texto.') }

    before { account.enable_features!('rag_corte_formatos') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end

  context 'with the flag on but no agent (a file sent in the chat)' do
    let(:agente) { nil }
    let(:corpo) { para('Coberturas', estilo: 'Heading1') + para('Texto.') }

    before { account.enable_features!('rag_corte_formatos') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end
end
