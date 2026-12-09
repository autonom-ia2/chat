require 'rails_helper'

RSpec.describe Autonomia::Agents::Knowledge::Processors::Link do
  subject(:processor) { described_class.new(source) }

  # IP público literal: o UrlGuard não resolve DNS, e o SafeFetch é stubado (sem rede no spec).
  let(:source) { double('source', external_link: 'https://93.184.216.34/', reference: nil) } # rubocop:disable RSpec/VerifiedDoubles

  def stub_page(html, content_type: 'text/html')
    result = double('result', tempfile: StringIO.new(html), content_type: content_type) # rubocop:disable RSpec/VerifiedDoubles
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
end
