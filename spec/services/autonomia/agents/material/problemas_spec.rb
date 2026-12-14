require 'rails_helper'

# #1426 (tema 4b) — a lista "um problema por vez" lida do que as conferências gravaram, com ids estáveis e só
# dados (o texto leigo é da tela). Fora da Fase 2 e na Lia: vazia.
RSpec.describe Autonomia::Agents::Material::Problemas do
  include_context 'with material do agente'

  def lista
    described_class.new(agent.reload).lista
  end

  def do_tipo(tipo)
    lista.select { |item| item['tipo'] == tipo }
  end

  it 'vazio: material que não teve texto nenhum' do
    ficha = material('ficha.pdf', status: :failed, error: 'empty_extraction', trechos: [])
    material('quebrado.pdf', status: :failed, error: 'ingestion_error', trechos: [])

    expect(do_tipo('vazio')).to eq([{ 'id' => "vazio-#{ficha.id}", 'tipo' => 'vazio', 'fontes' => [ficha.id], 'nome' => 'ficha.pdf' }])
  end

  # #3541 — o link que levou a um PDF sem texto grava o tipo lido depois do prefixo.
  it 'vazio: também o link que levou a um arquivo sem texto' do
    tabela = material('tabela.pdf', status: :failed, error: 'empty_extraction: pdf', trechos: [])

    expect(do_tipo('vazio').pluck('fontes')).to eq([[tabela.id]])
  end

  it 'leitura ruim e tabela sem cabeçalho: só enquanto a reprovação for a da conferência', :aggregate_failures do
    foto = material('tabela.jpg', source_type: 'foto', review_status: 'needs_resend',
                                  metadata: { 'conferencia' => { 'problema' => 'ocr', 'amostra' => [] } })
    planilha = material('bebidas.xlsx', review_status: 'needs_resend',
                                        metadata: { 'conferencia' => { 'problema' => 'sem_cabecalho', 'amostra' => ['Coca 350', '6,00'] } })
    material('relida.xlsx', review_status: 'accepted', metadata: { 'conferencia' => { 'problema' => 'sem_cabecalho' } })

    expect(do_tipo('ocr')).to eq([{ 'id' => "ocr-#{foto.id}", 'tipo' => 'ocr', 'fontes' => [foto.id], 'nome' => 'tabela.jpg',
                                    'foto' => true, 'amostra' => [] }])
    expect(do_tipo('sem_cabecalho').sole).to include('fontes' => [planilha.id], 'amostra' => ['Coca 350', '6,00'], 'foto' => false)
  end

  # #1426 (t4e): no material grande a tabela sem cabeçalho é aviso; o material segue aceito e o cartão aparece.
  it 'tabela sem cabeçalho de material grande: aparece como aviso, com o material aceito' do
    manual = material('manual.pdf', metadata: { 'conferencia' => { 'problema' => 'sem_cabecalho', 'amostra' => ['Cláusula 63'],
                                                                   'aviso' => true } })

    expect(do_tipo('sem_cabecalho').sole).to include('id' => "sem_cabecalho-#{manual.id}", 'fontes' => [manual.id],
                                                     'amostra' => ['Cláusula 63'], 'aviso' => true)
  end

  it 'tabela sem cabeçalho que reprovou o material não vem marcada como aviso' do
    material('bebidas.xlsx', review_status: 'needs_resend', metadata: { 'conferencia' => { 'problema' => 'sem_cabecalho' } })

    expect(do_tipo('sem_cabecalho').sole).not_to have_key('aviso')
  end

  it 'duplicado: fica o mais antigo; o par mantido pela pessoa não volta', :aggregate_failures do
    primeiro = material('horarios.pdf', metadata: { 'hash_do_texto' => 'abc' })
    segundo = material('horarios (1).pdf', metadata: { 'hash_do_texto' => 'abc' })
    material('outro.pdf', metadata: { 'hash_do_texto' => 'def' })

    expect(do_tipo('duplicado')).to eq([{ 'id' => "duplicado-#{primeiro.id}-#{segundo.id}", 'tipo' => 'duplicado',
                                          'fontes' => [primeiro.id, segundo.id], 'nome' => 'horarios.pdf',
                                          'outro' => 'horarios (1).pdf', 'manter' => primeiro.id, 'tirar' => segundo.id }])

    Autonomia::Agents::Agent.gravar_chave_do_material!(agent.id, 'conferencia_da_base', { 'duplicados_mantidos' => [[primeiro.id, segundo.id]] })
    expect(do_tipo('duplicado')).to be_empty
  end

  it 'contradição sem escolha, com o nome de onde está cada lado; a escolhida sai da lista' do
    site = material('site')
    pdf = material('horarios.pdf')
    opcoes = [{ 'fonte' => site.id, 'diz' => 'das 9h às 13h' }, { 'fonte' => pdf.id, 'diz' => 'das 9h às 12h' }]
    Autonomia::Agents::Agent.gravar_chave_do_material!(agent.id, 'conferencia_da_base', {
                                                         'contradicoes' => [
                                                           { 'id' => 'contradicao-a', 'assunto' => 'horário de sábado', 'opcoes' => opcoes,
                                                             'escolha' => nil },
                                                           { 'id' => 'contradicao-b', 'assunto' => 'preço', 'opcoes' => opcoes, 'escolha' => site.id }
                                                         ]
                                                       })

    expect(do_tipo('contradicao')).to eq([{ 'id' => 'contradicao-a', 'tipo' => 'contradicao', 'fontes' => [site.id, pdf.id],
                                            'assunto' => 'horário de sábado',
                                            'opcoes' => [{ 'valor' => site.id, 'onde' => 'site', 'diz' => 'das 9h às 13h' },
                                                         { 'valor' => pdf.id, 'onde' => 'horarios.pdf', 'diz' => 'das 9h às 12h' }] }])
  end

  it 'páginas de fora: o material vale; o cartão diz quantas foram lidas, do total, e por quê', :aggregate_failures do
    catalogo = material('catalogo.pdf', metadata: { 'paginas_de_fora' => { 'paginas_total' => 120, 'texto_teto' => 100,
                                                                           'texto_alem_do_teto' => 20 } })
    escaneado = material('escaneado.pdf', metadata: { 'paginas_de_fora' => { 'paginas_total' => 40, 'ocr_teto' => 30,
                                                                             'ocr_alem_do_teto' => 10, 'ocr_grandes' => [3],
                                                                             'ocr_prazo' => [], 'ocr_falhou' => [7, 8] } })
    antigo = material('antigo.pdf', metadata: { 'paginas_de_fora' => { 'ocr_prazo' => [12] } })

    expect(do_tipo('paginas_de_fora')).to eq([
                                               { 'id' => "paginas-#{catalogo.id}", 'tipo' => 'paginas_de_fora', 'fontes' => [catalogo.id],
                                                 'nome' => 'catalogo.pdf', 'motivos' => ['limite'], 'total' => 120, 'lidas' => 100 },
                                               { 'id' => "paginas-#{escaneado.id}", 'tipo' => 'paginas_de_fora', 'fontes' => [escaneado.id],
                                                 'nome' => 'escaneado.pdf', 'motivos' => %w[limite grande falha], 'total' => 40, 'lidas' => 27 },
                                               { 'id' => "paginas-#{antigo.id}", 'tipo' => 'paginas_de_fora', 'fontes' => [antigo.id],
                                                 'nome' => 'antigo.pdf', 'motivos' => ['tempo'] }
                                             ])
  end

  # #3540 — o arquivo lido até o teto em outra unidade: os slides com os números, o Word só como "a primeira parte".
  it 'páginas de fora: slides e a primeira parte de um Word, com a unidade', :aggregate_failures do
    deck = material('deck.pptx', source_type: 'pptx',
                                 metadata: { 'paginas_de_fora' => { 'unidade' => 'slides', 'texto_alem_do_teto' => 120, 'paginas_total' => 200 } })
    manual = material('manual.docx', source_type: 'docx', metadata: { 'paginas_de_fora' => { 'unidade' => 'parte', 'ate' => 'Plano 30' } })

    expect(do_tipo('paginas_de_fora')).to eq([
                                               { 'id' => "paginas-#{deck.id}", 'tipo' => 'paginas_de_fora', 'fontes' => [deck.id],
                                                 'nome' => 'deck.pptx', 'motivos' => ['limite'], 'unidade' => 'slides', 'total' => 200,
                                                 'lidas' => 80 },
                                               { 'id' => "paginas-#{manual.id}", 'tipo' => 'paginas_de_fora', 'fontes' => [manual.id],
                                                 'nome' => 'manual.docx', 'motivos' => ['limite'], 'unidade' => 'parte', 'ate' => 'Plano 30' }
                                             ])
  end

  # #3540 — depois do "Mandar o resto em outro arquivo", o cartão do lido em parte sai.
  it 'paginas_de_fora: o arquivo, até o resto vir em outro' do
    manual = material('manual.docx', source_type: 'docx', metadata: { 'paginas_de_fora' => { 'unidade' => 'parte' } })
    expect(do_tipo('paginas_de_fora').first).to include('fontes' => [manual.id])

    material('manual-final.docx', source_type: 'docx', metadata: { 'continua_de' => manual.id })
    expect(do_tipo('paginas_de_fora')).to eq([])
  end

  # #3540 — nem depois do "Já contei o que falta".
  it 'paginas_de_fora: nada do arquivo cujo resto foi contado na conversa' do
    material('manual.docx', source_type: 'docx',
                            metadata: { 'paginas_de_fora' => { 'unidade' => 'parte' }, 'resto_contado' => '2026-12-11T12:00:00Z' })

    expect(do_tipo('paginas_de_fora')).to eq([])
  end

  # #3543 — o site que passou do teto tem o cartão "li 20 de 34"; depois do "Ler as que faltaram", não tem mais.
  it 'paginas_de_fora: o site, até as páginas de fora virarem outro material' do
    fora = { 'paginas_de_fora' => { 'texto_alem_do_teto' => 14, 'paginas_total' => 34 } }
    site = material('https://loja.com.br/', source_type: 'link', metadata: fora)

    expect(do_tipo('paginas_de_fora').first).to include('fontes' => [site.id], 'total' => 34, 'lidas' => 20)

    material('https://loja.com.br/', source_type: 'link', metadata: { 'site' => { 'continua_de' => site.id } })
    expect(do_tipo('paginas_de_fora')).to eq([])
  end

  it 'fora da Fase 2 ou na Lia: nada', :aggregate_failures do
    material('ficha.pdf', status: :failed, error: 'empty_extraction', trechos: [])

    Autonomia::Agents::Fase2.desligar!(account)
    expect(lista).to eq([])

    Autonomia::Agents::Fase2.ligar!(account)
    agent.update_columns(agent_type: 'insurance_quote') # rubocop:disable Rails/SkipsModelValidations
    expect(lista).to eq([])
  end
end
