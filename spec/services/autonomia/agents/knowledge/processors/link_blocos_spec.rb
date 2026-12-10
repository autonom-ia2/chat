require 'rails_helper'

# #3618 (PR 2c, #3536) — a página do site lida pela árvore do HTML para o corte por seção: título com o nível, parágrafo,
# lista e tabela com cabeçalho. Só com a flag rag_corte_formatos; o texto devolvido é o de antes, sem os textos grudados.
RSpec.describe Autonomia::Agents::Knowledge::Processors::Link do
  let(:account) { create(:account) }
  let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: {}) }
  let(:fonte) do
    Struct.new(:id, :reference, :external_link, :source_type, :account, :agent, :blocos, keyword_init: true)
          .new(reference: 'https://93.184.216.34/', external_link: 'https://93.184.216.34/', source_type: 'link',
               account: account, agent: agente)
  end

  def ler(html)
    result = SafeFetch::Result.new(tempfile: StringIO.new(html.b), filename: 'pagina', content_type: 'text/html', charset: 'utf-8')
    allow(SafeFetch).to receive(:fetch).and_yield(result)
    texto = described_class.new(fonte).extract
    [texto, fonte.blocos]
  end

  # Num site real, `<b>…esfria.</b><span>A mensagem…</span>` virava "esfria.A mensagem" e o botão grudava no texto seguinte.
  it 'puts a space between sibling elements with nothing between them' do
    texto, = ler('<div><b>Contato que esfria.</b><span>A mensagem entra às 22h.</span></div>' \
                 '<div><a class="btn">Falar com a empresa</a><span>Não sabe por onde começar?</span></div>')

    expect(texto.split("\n\n")).to eq(['Contato que esfria. A mensagem entra às 22h.', 'Falar com a empresa Não sabe por onde começar?'])
  end

  it 'keeps the text between inline elements as written' do
    texto, = ler('<p>Fale com a <strong>equipe</strong> pelo <a href="#">WhatsApp</a>.</p>')

    expect(texto).to eq('Fale com a equipe pelo WhatsApp.')
  end

  it 'keeps a word split across two tags whole', :aggregate_failures do
    expect(ler('<p><b>Pal</b><i>avra</i> inteira.</p>').first).to eq('Palavra inteira.')
    expect(ler('<p>Parcela de R$ <b>1.</b><i>500</i>.</p>').first).to eq('Parcela de R$ 1.500.')
    expect(ler('<pre><b>Fim.</b><i>Outra</i></pre>').first).to eq('Fim.Outra')
  end

  it 'does not take quadratic time on a page with thousands of sibling elements' do
    html = "<div>#{'<b>Item.</b>' * 20_000}</div>"

    texto = nil
    # Linear, isto leva frações de segundo; com o XPath quadrático da primeira versão, mais de um minuto.
    expect(Benchmark.realtime { texto, = ler(html) }).to be < 10
    expect(texto.split.size).to eq(20_000)
  end

  it 'gives no blocks with the flag off' do
    _, blocos = ler('<h1>Clínica Vida</h1><p>Atendemos de segunda a sexta.</p>')

    expect(blocos).to be_nil
  end

  context 'with the flag on' do
    before { account.enable_features!('rag_corte_formatos') }

    it 'reads titles with their level and paragraphs, without menu, header and footer' do
      texto, blocos = ler(<<~HTML)
        <html><head><title>Clínica Vida</title></head><body>
          <header>Logo</header><nav><a href="/">Início</a></nav>
          <main>
            <h1>Atendimento</h1>
            <p>Atendemos de <b>segunda</b> a sexta.<br>Das 8h às 18h.</p>
            <div>Texto solto no bloco <span>com destaque</span>.</div>
            <h2>Convênios</h2>
            <p>Unimed e Amil.</p>
          </main>
          <footer>Todos os direitos</footer>
        </body></html>
      HTML

      expect(blocos).to eq([{ tipo: :paragrafo, texto: 'Clínica Vida' },
                            { tipo: :titulo, nivel: 1, texto: 'Atendimento' },
                            { tipo: :paragrafo, texto: "Atendemos de segunda a sexta.\nDas 8h às 18h." },
                            { tipo: :paragrafo, texto: 'Texto solto no bloco com destaque.' },
                            { tipo: :titulo, nivel: 2, texto: 'Convênios' },
                            { tipo: :paragrafo, texto: 'Unimed e Amil.' }])
      expect(texto).not_to include('Logo', 'Início', 'Todos os direitos')
    end

    it 'reads a list with one item per entry, the nested list after it, opened by the line before it' do
      _, blocos = ler(<<~HTML)
        <p>Leve estes documentos:</p>
        <ul><li>RG ou CNH</li><li>Comprovante <b>de residência</b><ul><li>conta de luz</li></ul></li></ul>
      HTML

      expect(blocos).to eq([{ tipo: :paragrafo, texto: "Leve estes documentos:\nRG ou CNH\nComprovante de residência\nconta de luz",
                              itens: ['Leve estes documentos:', 'RG ou CNH', 'Comprovante de residência', 'conta de luz'] }])
    end

    it 'reads a data table with the header of each column' do
      _, blocos = ler(<<~HTML)
        <table>
          <thead><tr><td>Plano</td><td>Preço</td></tr></thead>
          <tbody><tr><td>Básico</td><td>R$ 50</td></tr><tr><td>Ouro</td><td>R$ 90</td></tr></tbody>
        </table>
      HTML

      expect(blocos).to eq([{ tipo: :tabela, texto: "Plano: Básico | Preço: R$ 50\nPlano: Ouro | Preço: R$ 90",
                              itens: ['Plano: Básico | Preço: R$ 50', 'Plano: Ouro | Preço: R$ 90'] }])
    end

    it 'keeps the caption of a table as a paragraph before it' do
      _, blocos = ler('<table><caption>Valores para clientes antigos</caption><tr><th>Plano</th></tr><tr><td>Ouro</td></tr></table>')

      expect(blocos).to eq([{ tipo: :paragrafo, texto: 'Valores para clientes antigos' },
                            { tipo: :tabela, texto: 'Plano: Ouro', itens: ['Plano: Ouro'] }])
    end

    it 'keeps the caption of a table with no values' do
      _, blocos = ler('<table><caption>Tabela em atualização</caption><tr><td></td></tr></table><p>Fale conosco.</p>')

      expect(blocos).to eq([{ tipo: :paragrafo, texto: 'Tabela em atualização' }, { tipo: :paragrafo, texto: 'Fale conosco.' }])
    end

    it 'keeps what a list holds outside its items, but not its comments' do
      _, blocos = ler('<ul><!-- nota interna --><li>Plano Básico</li><div>Plano Ouro R$ 90</div></ul>')

      expect(blocos).to eq([{ tipo: :paragrafo, texto: "Plano Básico\nPlano Ouro R$ 90", itens: ['Plano Básico', 'Plano Ouro R$ 90'] }])
    end

    it 'reads a table without a header row as rows of cells' do
      _, blocos = ler('<table><tr><td>Básico</td><td>R$ 50</td></tr></table>')

      expect(blocos).to eq([{ tipo: :tabela, texto: 'Básico | R$ 50', itens: ['Básico | R$ 50'] }])
    end

    it 'reads a table used as the page skeleton as ordinary blocks' do
      _, blocos = ler('<table><tr><td><h2>Planos</h2><p>Temos dois planos.</p></td></tr></table>')

      expect(blocos).to eq([{ tipo: :titulo, nivel: 2, texto: 'Planos' }, { tipo: :paragrafo, texto: 'Temos dois planos.' }])
    end

    it 'keeps the lines of preformatted text' do
      _, blocos = ler("<pre>linha 1\n  linha 2</pre>")

      expect(blocos).to eq([{ tipo: :paragrafo, texto: "linha 1\n  linha 2" }])
    end

    it 'joins a short marketing section to the next one, with each title once' do
      _, blocos = ler(<<~HTML)
        <h2>Quer um produto pronto?</h2><p>Temos agentes prontos para seguros.</p><p>Fale com a gente.</p>
        <h2>Prefere que eu faça?</h2><p>Eu monto o agente com você, do zero, em duas semanas.</p>
      HTML
      trechos = Autonomia::Agents::Knowledge::CortePorSecao.new(blocos, documento: 'site').trechos

      expect(trechos.pluck(:text)).to eq(["site › Prefere que eu faça?\n\nQuer um produto pronto?\nTemos agentes prontos para seguros.\n\n" \
                                          "Fale com a gente.\n\nPrefere que eu faça?\nEu monto o agente com você, do zero, em duas semanas."])
    end

    it 'gives no blocks to the page read by the Guide tool (no material)' do
      guia = Autonomia::Agents::Tools::Native::GuiaPagina::Fonte.new('https://93.184.216.34/', nil)
      result = SafeFetch::Result.new(tempfile: StringIO.new('<h1>Guia</h1><p>Texto.</p>'.b), filename: 'p', content_type: 'text/html', charset: nil)
      allow(SafeFetch).to receive(:fetch).and_yield(result)

      expect(described_class.new(guia, arquivos: false).extract).to eq("Guia\n\nTexto.")
    end
  end
end
