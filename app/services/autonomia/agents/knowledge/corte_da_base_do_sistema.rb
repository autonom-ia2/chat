# #3570 — o corte das bases que o SISTEMA semeia: a base oficial do agente contratado (`Contratados::Base`) e o Guia da
# Plataforma (`Guide::Seed`). As duas são markdown nosso, um bloco por `### `.
#
# Antes, cada bloco virava um trecho, sem limite, e o prompt mostra só os primeiros `TETO` caracteres de cada trecho
# (`PromptBuilder::SNIPPET_MAX_CHARS`): a busca achava a cláusula pelo texto inteiro, e o modelo lia só o começo dela
# (linha de base de 09/12/2026: 32% do Guia, 41% do Justos e 25% da Universal nunca chegavam ao modelo).
#
# - Bloco que cabe no teto fica como está, byte a byte.
# - Bloco maior vira pedaços que cabem inteiros no teto, cortados pelo `CortePorSecao` (parágrafo; item de lista; frase;
#   o último parágrafo de um pedaço abre o seguinte). Cada pedaço começa pelo título do bloco e pelas linhas `fixas`
#   que o dono da base pede em todo pedaço (no Guia, a rota e o botão da tela, que o código lê do trecho).
# - Bloco com o corpo abaixo de `CortePorSecao::PISO` (o "toco": o título e uma linha) entra no começo do bloco seguinte,
#   uma vez só, como a junção do `CortePorSecao`. Sozinho, ele ganhava do bloco que tem a resposta.
# - O título vai à metadata (`section_heading`, `keywords`), que o Retriever usa no bônus de metadata.
# Nada aqui lê o texto da pessoa: a estrutura vem do markdown.
class Autonomia::Agents::Knowledge::CorteDaBaseDoSistema
  # Entra na versão da base (`Contratados::Base.versao_de`, `Guide::Seed.kb_version`): mudou o corte, mude a versão, e a
  # próxima rodada re-semeia os agentes sozinha.
  VERSAO = 'corte-1'.freeze
  TETO = Autonomia::Agents::PromptBuilder::SNIPPET_MAX_CHARS
  INICIO_DO_BLOCO = '### '.freeze
  ITEM_DE_LISTA = '- '.freeze
  LINHA_DE_TABELA = '|'.freeze
  # Entre o cabeçalho e o corpo do pedaço (`CortePorSecao#trecho`).
  SEPARADOR = "\n\n".freeze
  # Com menos corpo que isto por pedaço, as linhas fixas descem para o corpo: melhor o pedaço sem elas que dezenas de
  # pedaços de duas linhas.
  CORPO_MINIMO = 500

  # O texto em blocos que começam por `### ` (o que vem antes do primeiro bloco, como o comentário da fonte, fica fora).
  def self.blocos(texto)
    blocos = []
    texto.each_line do |linha|
      if linha.start_with?(INICIO_DO_BLOCO)
        blocos << +linha
      elsif blocos.any?
        blocos.last << linha
      end
    end
    blocos.map(&:strip)
  end

  # fixa: recebe uma linha do corpo e diz se ela vai em todo pedaço do bloco (nil: só o título).
  def initialize(texto, fixa: nil)
    @texto = texto
    @fixa = fixa
  end

  # -> [{ text:, metadata: }], na ordem do texto.
  def trechos
    juntar_tocos(self.class.blocos(@texto)).each_with_index.flat_map do |bloco, indice|
      titulo = titulo_de(bloco)
      pedacos(bloco).each_with_index.map do |texto, parte|
        { text: texto, metadata: { section_heading: titulo, material_type: 'secao', char_span: texto.length,
                                   keywords: Autonomia::Agents::Knowledge::Chunker.keywords_for("#{titulo} #{corpo_de(texto)}"),
                                   bloco: indice, parte: parte } }
      end
    end
  end

  private

  def pedacos(bloco)
    return [bloco] if bloco.length <= TETO

    primeira, *linhas = bloco.lines.map(&:rstrip)
    fixas, corpo = @fixa ? linhas.partition { |linha| @fixa.call(linha) } : [[], linhas]
    cabecalho = [primeira, *fixas].join("\n")
    cabecalho, corpo = sem_fixas(primeira, linhas) if TETO - cabecalho.length - SEPARADOR.length < CORPO_MINIMO
    blocos = [{ tipo: :titulo, nivel: 1, texto: cabecalho }] + paragrafos(corpo).map { |texto| { tipo: :paragrafo, texto: texto } }
    Autonomia::Agents::Knowledge::CortePorSecao.new(blocos, documento: nil, maximo: TETO - cabecalho.length - SEPARADOR.length,
                                                            itens: false).trechos.pluck(:text)
  end

  # Cabeçalho longo demais: as fixas descem para o corpo; e o título que sozinho não deixa CORPO_MINIMO (nenhuma base de
  # hoje) vai inteiro ao corpo, com o começo dele no cabeçalho, para o corte nunca receber máximo zero.
  def sem_fixas(primeira, linhas)
    limite = TETO - SEPARADOR.length - CORPO_MINIMO
    primeira.length <= limite ? [primeira, linhas] : [primeira[0, limite], [primeira, *linhas]]
  end

  # Os parágrafos do corpo (separados por linha em branco). A lista em que toda linha é item, e a tabela em que toda
  # linha é fileira, viram um parágrafo por item ou fileira: o corte cai entre dois, não no meio de um.
  def paragrafos(linhas)
    grupos = linhas.slice_when { |anterior, linha| em_branco?(anterior) || em_branco?(linha) }
                   .reject { |grupo| grupo.all? { |linha| em_branco?(linha) } }
    grupos.flat_map { |grupo| lista?(grupo) ? grupo : [grupo.join("\n")] }
  end

  def em_branco?(linha)
    linha.strip.empty?
  end

  def lista?(grupo)
    grupo.all? { |linha| linha.start_with?(ITEM_DE_LISTA) } || grupo.all? { |linha| linha.start_with?(LINHA_DE_TABELA) }
  end

  # O toco entra no começo do bloco seguinte, depois do título dele (o pedaço começa sempre pelo título do bloco). Uma
  # vez só: o bloco que recebeu não vai adiante.
  def juntar_tocos(blocos)
    recebido = nil
    blocos.each_with_index.filter_map do |bloco, indice|
      bloco = com_toco(bloco, recebido) if recebido
      juntar = recebido.nil? && toco?(bloco) && indice + 1 < blocos.size
      recebido = juntar ? bloco : nil
      bloco unless juntar
    end
  end

  def com_toco(bloco, toco)
    primeira, resto = bloco.split("\n", 2)
    [primeira, toco.delete_prefix(INICIO_DO_BLOCO), resto.to_s.strip].reject(&:empty?).join(SEPARADOR)
  end

  def toco?(bloco)
    corpo_de(bloco).length < Autonomia::Agents::Knowledge::CortePorSecao::PISO
  end

  def titulo_de(bloco)
    bloco.lines.first.to_s.delete_prefix(INICIO_DO_BLOCO).strip
  end

  def corpo_de(texto)
    texto.split("\n", 2).last.to_s.strip
  end
end
