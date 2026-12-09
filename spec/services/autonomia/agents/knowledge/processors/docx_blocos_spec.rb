require 'rails_helper'

# #1431 (PR 2a, #3536) — com a flag rag_corte_por_estrutura, o DOCX da base entrega os blocos pela estrutura do Word: o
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
    before { account.enable_features!('rag_corte_por_estrutura') }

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

    context 'with a table' do
      let(:corpo) { "<w:tbl>#{linha('Plano', 'Preco')}#{linha('Ouro', 'R$ 90')}#{linha('Prata', '')}</w:tbl>" }

      it 'puts the header of each column on every row, and leaves the empty cell out' do
        expect(blocos).to eq([{ tipo: :tabela, texto: "Plano: Ouro | Preco: R$ 90\nPlano: Prata",
                                itens: ['Plano: Ouro | Preco: R$ 90', 'Plano: Prata'] }])
      end
    end

    context 'with a merged header cell' do
      let(:corpo) do
        mesclada = "<w:tc><w:tcPr><w:gridSpan w:val=\"2\"/></w:tcPr>#{para('Franquia')}</w:tc>"
        "<w:tbl><w:tr>#{mesclada}#{celula('Plano')}</w:tr>#{linha('Casco', '10%', 'Ouro')}</w:tbl>"
      end

      it 'gives the merged title to every column under it' do
        expect(blocos.first[:itens]).to eq(['Franquia: Casco | Franquia: 10% | Plano: Ouro'])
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

    it 'returns the same text as before' do
      fonte.file = double('attachment', attached?: true, download: montar_docx(para('Um') + para('Dois'), nil)) # rubocop:disable RSpec/VerifiedDoubles
      expect(described_class.new(fonte).extract).to eq("Um\nDois")
    end
  end

  context 'with the flag off' do
    let(:corpo) { para('Coberturas', estilo: 'Heading1') + para('Texto.') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end

  context 'with the flag on but an agent the platform keeps (Lia)' do
    let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: true, config: {}) }
    let(:corpo) { para('Coberturas', estilo: 'Heading1') + para('Texto.') }

    before { account.enable_features!('rag_corte_por_estrutura') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end
end
