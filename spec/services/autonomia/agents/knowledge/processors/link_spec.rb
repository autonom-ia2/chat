require 'rails_helper'

RSpec.describe Autonomia::Agents::Knowledge::Processors::Link do
  subject(:processor) { described_class.new(source) }

  # IP público literal: o UrlGuard não resolve DNS, e o SafeFetch é stubado (sem rede no spec).
  let(:source) { double('source', external_link: 'https://93.184.216.34/', reference: nil) } # rubocop:disable RSpec/VerifiedDoubles

  # Como o SafeFetch entrega: o tempfile é binário, e o charset é o do Content-Type (nil quando o servidor não diz).
  def stub_page(html, content_type: 'text/html', charset: nil)
    result = SafeFetch::Result.new(tempfile: StringIO.new(html.b), filename: 'pagina', content_type: content_type, charset: charset)
    allow(SafeFetch).to receive(:fetch).and_yield(result)
  end

  describe '#extract' do
    # #3531: doc.text grudava os blocos ("repetitivo.Quem decide é você.Eu começo"). Com o texto grudado,
    # o Chunker via uma "pergunta" de 967 caracteres e repetia o mesmo trecho centenas de vezes.
    it 'separates block elements instead of gluing their text together' do
      stub_page(<<~HTML)
        <html><body><main>
          <h1>A IA faz o repetitivo.</h1><p>Quem decide é você.</p><div>Eu começo pelo trabalho que mais se repete.</div>
          <ul><li>Primeiro item</li><li>Segundo item</li></ul>
          <p>Linha um<br>Linha dois</p>
        </main></body></html>
      HTML

      text = processor.extract

      expect(text).not_to include('repetitivo.Quem')
      expect(text).not_to include('você.Eu')
      expect(text).not_to include('itemSegundo')
      paragraphs = text.split("\n\n")
      expect(paragraphs).to include('A IA faz o repetitivo.', 'Quem decide é você.', 'Primeiro item', 'Segundo item')
      expect(paragraphs).to include("Linha um\nLinha dois")
    end

    it 'keeps inline elements on the same line and drops menu, header and footer' do
      stub_page(<<~HTML)
        <html><body>
          <header>Logo do site</header><nav><a href="/">Início</a></nav>
          <p>Fale com a <strong>equipe</strong> pelo <a href="#">WhatsApp</a>&nbsp;agora.</p>
          <script>var x = 1;</script>
          <footer>Todos os direitos reservados</footer>
        </body></html>
      HTML

      expect(processor.extract).to eq('Fale com a equipe pelo WhatsApp agora.')
    end

    it 'ignores the line breaks of the HTML source inside a block' do
      stub_page("<p>Texto quebrado\n      no código-fonte\n\n      da página.</p>")

      expect(processor.extract).to eq('Texto quebrado no código-fonte da página.')
    end

    it 'keeps the title apart, table rows as cells and preformatted lines' do
      stub_page(<<~HTML)
        <html><head><title>Corretora Exemplo</title></head><body>
          <a href="#c">Pular para o conteúdo</a>
          <table><tr><td><p>Plano</p></td><td><p>Preço</p></td></tr><tr><td>Básico</td><td>R$ 50</td></tr></table>
          <pre>linha 1
        linha 2</pre>
        </body></html>
      HTML

      paragraphs = processor.extract.split("\n\n")

      expect(paragraphs).to include('Corretora Exemplo', 'Pular para o conteúdo', 'Básico | R$ 50', "linha 1\nlinha 2")
      expect(paragraphs).not_to include('|')
    end

    it 'keeps the line breaks of a plain text page' do
      stub_page("Nome: Plano Basico\nPreco: R$ 50\nCarencia: nenhuma", content_type: 'text/plain')

      expect(processor.extract).to eq("Nome: Plano Basico\nPreco: R$ 50\nCarencia: nenhuma")
    end
  end

  # #3541 — o corpo chega em bytes. Antes, a página UTF-8 sem <meta charset> saía com o acento quebrado ("BÃ¡sico").
  describe 'the charset of the page' do
    let(:latin1) { "<p>Pre\xE7o do plano b\xE1sico</p>".b }

    it 'reads UTF-8 bytes as UTF-8 when nothing is announced' do
      stub_page('<p>Preço do plano básico</p>')

      expect(processor.extract).to eq('Preço do plano básico')
    end

    it 'uses the charset the server announced', :aggregate_failures do
      stub_page(latin1, charset: 'iso-8859-1')
      expect(processor.extract).to eq('Preço do plano básico')

      stub_page(latin1, content_type: 'text/plain', charset: 'windows-1252')
      expect(described_class.new(source).extract).to eq('Preço do plano básico')
    end

    it "falls back to the page's own meta charset when the server says nothing" do
      stub_page("<html><head><meta charset=\"iso-8859-1\"></head><body>#{latin1}</body></html>".b)

      expect(processor.extract).to eq('Preço do plano básico')
    end

    it 'treats an unknown or binary announced charset as not announced', :aggregate_failures do
      %w[x-desconhecido binary ascii-8bit].each do |charset|
        stub_page('<p>Preço do plano básico</p>', charset: charset)
        expect(described_class.new(source).extract).to eq('Preço do plano básico')
      end
    end

    # Os bytes C2 A3 são UTF-8 válido ("£") e também Shift_JIS ("ﾂ｣"): a declaração da página vale mais que o palpite.
    it "prefers the page's meta charset over guessing UTF-8 from the bytes" do
      stub_page("<html><head><meta charset=\"shift_jis\"></head><body><p>\xC2\xA3</p></body></html>".b)

      expect(processor.extract).to eq('ﾂ｣')
    end

    it 'ignores a meta tag written inside a JSON or text page' do
      stub_page(%({"nota": "<meta charset='windows-1252'>", "plano": "Preço básico"}), content_type: 'application/json')

      expect(processor.extract).to include('Preço básico')
    end

    it 'reads ISO-8859-1 as the web does, keeping the euro sign and curly quotes' do
      stub_page("<p>\x80 50 \x93por m\xEAs\x94</p>".b, charset: 'iso-8859-1')

      expect(processor.extract).to eq('€ 50 “por mês”')
    end
  end
end
