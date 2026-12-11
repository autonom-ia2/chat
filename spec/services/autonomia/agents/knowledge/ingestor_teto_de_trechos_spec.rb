require 'rails_helper'

# #3540 — o teto de trechos por material (Ingestor::MAX_TRECHOS) corta só o que passa da página de antes
# (Ingestor::MAX_PAGINAS_DE_ANTES): a tabela de 300 páginas que hoje entra inteira continua inteira. PDF de tabela de
# verdade, montado em memória como no pdf_blocos_spec (cada célula na sua coluna, cabeçalho em negrito); os vetores e o
# banco ficam de fora (o replace_knowledge recebe os trechos).
RSpec.describe Autonomia::Agents::Knowledge::Ingestor do
  let(:account) { create(:account) }
  let(:agent) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente Teste', agent_type: 'support') }
  let(:colunas) { [54, 200, 330, 450] }

  def pdf_de_tabela(paginas, fileiras)
    ids = Array.new(paginas) { |indice| 5 + (2 * indice) }
    objetos = ['<< /Type /Catalog /Pages 2 0 R >>',
               "<< /Type /Pages /Kids [#{ids.map { |id| "#{id} 0 R" }.join(' ')}] /Count #{paginas} >>",
               '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
               '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>']
    paginas.times do |indice|
      conteudo = celulas(indice, fileiras).map { |texto, y, fonte, x| "BT /#{fonte} 9 Tf #{x} #{y} Td (#{texto}) Tj ET" }.join("\n")
      objetos << '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> ' \
                 "/Contents #{ids[indice] + 1} 0 R >>"
      objetos << "<< /Length #{conteudo.bytesize} >>\nstream\n#{conteudo}\nendstream"
    end
    montar(objetos)
  end

  def celulas(indice, fileiras)
    cabecalho = %w[Plano Cobertura Carencia Preco].each_with_index.map { |titulo, coluna| [titulo, 760, 'F2', colunas[coluna]] }
    corpo = (1..fileiras).flat_map do |fileira|
      numero = (indice * fileiras) + fileira
      valores = ["Plano #{numero}", "Nacional #{numero % 7}", "#{30 + (numero % 5)} dias", format('R$ %.2f', 90 + (numero * 0.5))]
      valores.each_with_index.map { |valor, coluna| [valor, 760 - (fileira * 18), 'F1', colunas[coluna]] }
    end
    [["Tabela de precos #{indice + 1}", 790, 'F2', 54], *cabecalho, *corpo]
  end

  def montar(objetos)
    corpo = +"%PDF-1.4\n"
    posicoes = objetos.each_with_index.map { |objeto, i| corpo.bytesize.tap { corpo << "#{i + 1} 0 obj\n#{objeto}\nendobj\n" } }
    linhas = posicoes.map { |posicao| format("%010d 00000 n \n", posicao) }.join
    "#{corpo}xref\n0 #{posicoes.size + 1}\n0000000000 65535 f \n#{linhas}" \
      "trailer\n<< /Size #{posicoes.size + 1} /Root 1 0 R >>\nstartxref\n#{corpo.bytesize}\n%%EOF\n"
  end

  def material(paginas, fileiras)
    Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'pdf', reference: 'tabela.pdf', status: :pending).tap do |fonte|
      fonte.file.attach(io: StringIO.new(pdf_de_tabela(paginas, fileiras)), filename: 'tabela.pdf', content_type: 'application/pdf')
    end
  end

  # Os trechos que iriam ao banco.
  def trechos_gravados(fonte)
    ingestor = described_class.new(source: fonte, token: fonte.begin_ingestion!)
    gravados = nil
    allow(ingestor).to receive(:replace_knowledge) { |entries, _vetores| (gravados = entries).size }
    ingestor.perform
    gravados
  end

  before do
    Autonomia::Agents::Fase2.ligar!(account)
    account.enable_features!('rag_corte_por_estrutura')
    embedder = instance_double(Autonomia::Agents::EmbeddingService)
    allow(embedder).to receive(:embed_batch) { |textos| textos.map { [0.1] } }
    allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(embedder)
    classificador = instance_double(Autonomia::Agents::Knowledge::DocumentClassifier, classify: {})
    allow(Autonomia::Agents::Knowledge::DocumentClassifier).to receive(:new).and_return(classificador)
  end

  it 'keeps a 300-page table whole, above 6 thousand pieces, as before', :aggregate_failures do
    fonte = material(300, 20)
    trechos = trechos_gravados(fonte)

    expect(trechos.size).to be > described_class::MAX_TRECHOS
    expect(trechos.last[:text]).to include('Plano 6000')
    expect(fonte.paginas_de_fora).to be_nil
  end

  it 'cuts only after the page of before and tells how many pages were read', :aggregate_failures do
    stub_const("#{described_class}::MAX_TRECHOS", 50)
    stub_const("#{described_class}::MAX_PAGINAS_DE_ANTES", 3)
    fonte = material(12, 20)
    trechos = trechos_gravados(fonte)

    expect(trechos.map { |trecho| Array(trecho[:paginas_do_trecho] || trecho[:paginas]).first }.max).to eq(3)
    expect(trechos.last(2).pluck(:text).join).to include('Plano 60')
    expect(fonte.paginas_de_fora).to include('paginas_total' => 12, 'texto_alem_do_teto' => 9, 'trechos_teto' => 50)
    resumo = Autonomia::Agents::Material::PaginasDeFora.resumo(fonte.paginas_de_fora)
    expect(resumo).to eq('motivos' => ['limite'], 'total' => 12, 'lidas' => 3)
  end

  it 'leaves the account outside Phase 2 as before, with no cut', :aggregate_failures do
    Autonomia::Agents::Fase2.desligar!(account)
    stub_const("#{described_class}::MAX_TRECHOS", 2)
    stub_const("#{described_class}::MAX_PAGINAS_DE_ANTES", 0)
    fonte = material(12, 20)

    expect(trechos_gravados(fonte).size).to be > 2
    expect(fonte.paginas_de_fora).to be_nil
  end
end
