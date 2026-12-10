# #1431 (F1, PR 2b #3536) — os blocos da planilha (XLSX e CSV) para o corte por seção, pela posição das células:
# - cada aba vira uma seção com o nome dela (o CSV, que tem uma só, fica sob o nome do documento);
# - dentro da aba, uma tabela é uma sequência de linhas com duas células ou mais; a linha vazia e a linha de uma célula
#   só (o título "PREFEITURA…", "ADMINISTRAÇÃO LOCAL DA OBRA") separam uma tabela da outra, mas a de uma célula no meio
#   da tabela, à direita da primeira coluna ("Sob consulta" na coluna do preço), é fileira dela;
# - a primeira linha da tabela é o cabeçalho quando há linha embaixo e nenhuma célula dela é número; a tabela sem
#   cabeçalho próprio e sem título acima continua com o cabeçalho da anterior da mesma aba (a planilha que pula uma linha
#   no meio);
# - a linha de uma célula só logo antes do cabeçalho é o título da tabela (subseção); as outras, e a tabela sem cabeçalho
#   quando a aba ainda não teve um ("Data base: | ABRIL/2022"), são texto da seção;
# - cada fileira sai "Coluna: valor | Coluna: valor", e a célula vazia fica fora sem desalinhar as outras colunas;
# - a tabela com cabeçalho e duas fileiras ou mais começa pelo retrato dela (as colunas e quantas linhas tem), um trecho
#   só, e as fileiras vão em grupos de LINHAS_POR_TRECHO: cada grupo é um trecho só (`sozinho`), com as linhas da planilha
#   que cobre (`linhas`). Cada fileira do grupo também é trecho de item: a busca acha a fileira do item perguntado e
#   devolve o grupo dela (SecoesDosItens). Só o grupo inteiro, na tabela longa, ficava longe da pergunta sobre um item
#   (placar do 2b). O resto da planilha (o retrato, as linhas soltas) não vira item (`sem_item`).
# Nada aqui lê o que a pessoa escreveu: só se a célula tem valor, se é número e onde está.
module Autonomia::Agents::Knowledge::Processors::PlanilhaBlocos
  include Autonomia::Agents::Knowledge::Processors::Blocos

  # Medido no placar do 2b (docs/audit/2026-12-09-rag-pr2b/placar.md): com a fileira como item, 5 achou tanto quanto 10
  # (melhor na tabela longa) e o grupo que vai ao prompt tem a metade do tamanho.
  LINHAS_POR_TRECHO = 5
  # #3626 — o teto do corte conta o trecho inteiro: o grupo deixa ESPACO_DO_CAMINHO para o caminho (documento › aba), e o
  # corte não o divide. Caminho maior que isso: o corte divide o grupo entre fileiras, e cada parte fica com as linhas do grupo.
  ESPACO_DO_CAMINHO = 200
  MAXIMO_DO_GRUPO = Autonomia::Agents::Knowledge::CortePorSecao::MAXIMO - ESPACO_DO_CAMINHO
  ROTULO_DAS_COLUNAS = 'Colunas'.freeze
  ROTULO_DAS_LINHAS = 'linhas'.freeze
  MOEDA = 'R$'.freeze
  # A linha de uma célula só; `numero` é o da linha na planilha.
  Solta = Struct.new(:numero, :texto)
  # Linhas seguidas com duas células ou mais, cada uma [número, células].
  Fileiras = Struct.new(:linhas)

  private

  # `abas`: [[nome ou nil, [[número da linha, [texto de cada célula]], ...]], ...]. A célula vazia é ''.
  def blocos_da_planilha(abas)
    abas.flat_map do |nome, linhas|
      corpo = blocos_da_aba(linhas)
      next [] if corpo.empty?

      nome.present? ? [bloco_de_titulo(1, nome), *corpo] : corpo
    end
  end

  # `aba`: os blocos até aqui, as linhas soltas ainda sem lugar e o último cabeçalho da aba.
  def blocos_da_aba(linhas)
    aba = { blocos: [], soltas: [], cabecalho: nil }
    pedacos_da_aba(linhas).each do |pedaco|
      next aba[:soltas] << pedaco if pedaco.is_a?(Solta)

      blocos_das_fileiras(aba, pedaco.linhas)
    end
    aba[:blocos] + linhas_soltas(aba[:soltas])
  end

  # As fileiras sob o cabeçalho delas, com a linha solta logo acima como título; sem cabeçalho, viram texto.
  def blocos_das_fileiras(aba, fileiras)
    proprio = cabecalho_proprio(fileiras)
    cabecalho = cabecalho_das(aba, fileiras, proprio)
    titulo = aba[:soltas].pop if cabecalho
    aba[:blocos].concat(linhas_soltas(aba[:soltas]))
    aba[:soltas] = []
    aba[:blocos] << bloco_de_titulo(2, titulo.texto) if titulo
    return aba[:blocos] << paragrafo_das_fileiras(fileiras) if cabecalho.nil?

    aba[:blocos].concat(blocos_da_tabela(cabecalho, fileiras, proprio: proprio.present?))
  end

  # O cabeçalho próprio, que passa a ser o da aba; sem ele, o da tabela anterior da aba, se as fileiras cabem nele e não
  # há título no meio (o título abre outra tabela: "Estoque" depois da lista de preços não leva a coluna "Valor").
  def cabecalho_das(aba, fileiras, proprio)
    return aba[:cabecalho] = proprio if proprio

    aba[:cabecalho] if aba[:soltas].empty? && cabe_no_cabecalho?(fileiras, aba[:cabecalho])
  end

  # A aba em pedaços, na ordem: Solta para a linha de uma célula só e Fileiras para as linhas seguidas com duas células
  # ou mais. Fora da tabela, a linha vazia só separa, e a linha que só tem um número também: sem rótulo nenhum, ele não
  # diz o que é (é o "0" que a fórmula deixa em cada linha vazia de um formulário de custos, repetido centenas de vezes).
  def pedacos_da_aba(linhas)
    pedacos = []
    seguidas = false
    linhas.each_with_index do |(numero, celulas), indice|
      cheias = celulas.compact_blank
      fileira = cheias.size > 1 || (seguidas && no_meio_da_tabela?(cheias, celulas, linhas, indice))
      if fileira
        pedacos << Fileiras.new([]) unless seguidas
        pedacos.last.linhas << [numero, celulas]
      elsif !separadora?(cheias)
        pedacos << Solta.new(numero, cheias.first)
      end
      seguidas = fileira
    end
    pedacos
  end

  # A linha de uma célula só, logo depois de uma fileira, ainda é da tabela quando outra fileira vem antes da próxima
  # linha vazia e a célula está à direita da primeira coluna dela ("Sob consulta" na coluna do preço). Na primeira coluna
  # é o título da tabela seguinte, colado entre duas ("ADMINISTRAÇÃO LOCAL DA OBRA", "COMPOSIÇÃO DE CUSTOS…" na planilha
  # real), e a de um número só continua separando (os "0" dos formulários).
  def no_meio_da_tabela?(cheias, celulas, linhas, indice)
    return false unless cheias.one? && !numero?(cheias.first)

    seguinte = fileira_adiante(linhas, indice)
    !seguinte.nil? && primeira_coluna(celulas) > primeira_coluna(seguinte)
  end

  def primeira_coluna(celulas)
    celulas.index(&:present?)
  end

  # As células da próxima linha com duas ou mais, se ela vem antes de uma linha vazia.
  def fileira_adiante(linhas, indice)
    (indice + 1...linhas.size).each do |proxima|
      celulas = linhas[proxima].last
      cheias = celulas.compact_blank.size
      return(cheias > 1 ? celulas : nil) unless cheias == 1
    end
    nil
  end

  def separadora?(cheias)
    cheias.empty? || (cheias.one? && numero?(cheias.first))
  end

  # O cabeçalho da tabela: a primeira fileira, se há fileira embaixo, nenhuma célula dela é número e nenhum título de
  # coluna passa do teto (Blocos::MAXIMO_DO_TITULO_DA_COLUNA: o título longo é conteúdo).
  def cabecalho_proprio(fileiras)
    return if fileiras.size < 2

    celulas = fileiras.first.last
    return if celulas.any? { |celula| numero?(celula) || celula.length > MAXIMO_DO_TITULO_DA_COLUNA }

    celulas
  end

  # A tabela sem cabeçalho próprio continua a anterior só se cada valor dela cai numa coluna que tem título: a linha de
  # outro formato (o "F - Transporte | km | Código…" de um formulário) não ganha os títulos de outra tabela.
  def cabe_no_cabecalho?(fileiras, cabecalho)
    return false if cabecalho.nil?

    fileiras.all? { |_, celulas| celulas.each_index.all? { |coluna| celulas[coluna].blank? || cabecalho[coluna].present? } }
  end

  # Número como a planilha o mostra: "79.9", "1500", "15%", "79,9", "1.500,00", "R$ 45,00". Com vírgula, o ponto é o
  # do milhar.
  def numero?(celula)
    texto = celula.delete_prefix(MOEDA).strip.delete_suffix('%')
    texto = texto.delete('.').tr(',', '.') if texto.include?(',')
    !Float(texto, exception: false).nil?
  end

  def linhas_soltas(soltas)
    soltas.map { |solta| bloco_de_paragrafo(solta.texto, linhas: [solta.numero, solta.numero]).merge(sem_item: true) }
  end

  def paragrafo_das_fileiras(fileiras)
    texto = fileiras.map { |_, celulas| celulas.compact_blank.join(ENTRE_CELULAS) }.join("\n")
    bloco_de_paragrafo(texto, linhas: [fileiras.first.first, fileiras.last.first]).merge(sem_item: true)
  end

  # A tabela com cabeçalho próprio (a primeira fileira) e duas fileiras ou mais abre com o retrato dela; a que continua a
  # anterior, não. A de uma fileira só também não: o retrato não diz nada que a fileira não diga, e nos formulários da
  # planilha real ("Codigo | Serviço : | <nome do item> | Unidade:" sobre uma linha) o nome do item sem o preço disputava
  # a busca com a fileira da tabela de preços.
  def blocos_da_tabela(cabecalho, fileiras, proprio:)
    fileiras = fileiras.drop(1) if proprio
    return [] if fileiras.empty?

    grupos = grupos_de_fileiras(cabecalho, fileiras)
    return grupos unless proprio && fileiras.size > 1

    retrato = bloco_de_paragrafo(retrato_da_tabela(cabecalho, fileiras.size), linhas: [fileiras.first.first, fileiras.last.first])
    [retrato.merge(sozinho: true, sem_item: true), *grupos]
  end

  def retrato_da_tabela(cabecalho, quantas)
    "#{ROTULO_DAS_COLUNAS}: #{cabecalho.compact_blank.join(', ')} (#{quantas} #{ROTULO_DAS_LINHAS})"
  end

  # Até LINHAS_POR_TRECHO fileiras por grupo, sem passar de MAXIMO_DO_GRUPO: o corte não divide o grupo, e as linhas dele
  # são as do trecho.
  def grupos_de_fileiras(cabecalho, fileiras)
    rotuladas = fileiras.filter_map { |numero, celulas| fileira_rotulada(cabecalho, celulas)&.then { |texto| [numero, texto] } }
    grupos = rotuladas.each_with_object([]) do |fileira, lista|
      cabe_no_grupo?(lista.last, fileira) ? lista.last << fileira : lista << [fileira]
    end
    grupos.map { |grupo| bloco_do_grupo(grupo) }
  end

  def cabe_no_grupo?(grupo, fileira)
    return false if grupo.nil? || grupo.size >= LINHAS_POR_TRECHO

    grupo.sum { |_, texto| texto.length + 1 } + fileira.last.length <= MAXIMO_DO_GRUPO
  end

  def bloco_do_grupo(grupo)
    itens = grupo.map(&:last)
    { tipo: :tabela, texto: itens.join("\n"), itens: itens, sozinho: true, linhas: [grupo.first.first, grupo.last.first] }
  end
end
