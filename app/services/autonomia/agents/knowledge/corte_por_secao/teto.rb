# #3626 — o teto do CortePorSecao conta o trecho inteiro: caminho, títulos e corpo. É o mesmo número que o prompt entrega
# (PromptBuilder::SNIPPET_MAX_CHARS), e nada do fim do trecho some. O corpo fica com o que sobra do rótulo, e nunca com
# menos de CORPO_MINIMO do teto: o caminho longo demais perde o começo, nunca o corpo. O parágrafo e a fileira de tabela
# maiores que o espaço são fatiados no fim de frase (ou no espaço), nunca no meio da palavra.
module Autonomia::Agents::Knowledge::CortePorSecao::Teto
  private

  # O rótulo que cabe deixando ao corpo (e à abertura da lista, no item: `junto`) pelo menos CORPO_MINIMO do teto. O que
  # não cabe sai do começo: o fim do caminho é o título da própria seção, o que mais ajuda a achar.
  def rotulo_no_teto(rotulo, junto: 0)
    return rotulo if rotulo.blank?

    cabe = @maximo - (@maximo * self.class::CORPO_MINIMO).ceil - self.class::JUNTA_DO_ROTULO.length - junto
    return rotulo if rotulo.length <= cabe

    cortado = self.class::CORTADO
    cabe > cortado.length ? "#{cortado}#{rotulo[(rotulo.length - cabe + cortado.length)..]}" : ''
  end

  # O que sobra do teto para o corpo, depois do rótulo (e da abertura, no item).
  def espaco_do_corpo(rotulo, junto: 0)
    [@maximo - (rotulo.present? ? rotulo.length + self.class::JUNTA_DO_ROTULO.length : 0) - junto, 1].max
  end

  # O título da seção que recebeu a irmã entra antes do corte, para caber no mesmo espaço.
  def com_titulo_na_frente(paragrafo)
    paragrafo[:titulo] ? "#{paragrafo[:titulo]}\n#{paragrafo[:texto]}" : paragrafo[:texto]
  end

  # A tabela maior que o espaço vira partes de fileiras inteiras (cada fileira já traz o cabeçalho das colunas); a fileira
  # maior que o espaço, sozinha, é fatiada como o parágrafo.
  def partes_da_tabela(tabela, espaco)
    inteira = com_titulo_na_frente(tabela)
    return [inteira] if inteira.length <= espaco

    partes = fileiras_no_espaco(tabela, espaco).each_with_object([[]]) do |fileira, grupos|
      grupos << [] if grupos.last.any? && grupos.last.sum(&:length) + grupos.last.size + fileira.length > espaco
      grupos.last << fileira
    end
    partes.map { |pedaco| pedaco.join("\n") }
  end

  def fileiras_no_espaco(tabela, espaco)
    primeira, *resto = tabela[:itens]
    primeira = "#{tabela[:titulo]}\n#{primeira}" if tabela[:titulo]
    [primeira, *resto].flat_map { |fileira| fatias(fileira, espaco) }
  end

  # O rótulo do item e o espaço do corpo dele: o que sobra do rótulo e da abertura, e nunca mais que o da seção, para os
  # cortes caírem no mesmo lugar.
  def rotulo_e_espaco_do_item(secao, abertura, da_secao)
    junto = abertura ? abertura.length + 1 : 0
    rotulo = rotulo_no_teto(rotulo_da(secao, 'item'), junto: junto)
    [rotulo, [da_secao, espaco_do_corpo(rotulo, junto: junto)].min]
  end

  # Os pedaços do item cortados onde o trecho da seção corta, para o item achar o trecho que o contém (PaiDoItem). O item
  # que é o parágrafo inteiro, ou a primeira fileira, leva no corte o título da seção que recebeu a irmã, como na seção, e
  # o tira do primeiro pedaço: o trecho de item já começa por ele.
  def fatias_do_item(item, paragrafo, espaco)
    prefixo = titulo_do_corte(item, paragrafo)
    primeira, *resto = fatias("#{prefixo}#{item[:texto]}", espaco)
    [primeira.delete_prefix(prefixo), *resto]
  end

  def titulo_do_corte(item, paragrafo)
    return '' unless paragrafo[:titulo]

    inteiro = item[:texto] == paragrafo[:texto] || (paragrafo[:tipo] == :tabela && item[:texto] == paragrafo[:itens].first)
    inteiro ? "#{paragrafo[:titulo]}\n" : ''
  end

  def fatias(texto, espaco)
    resto = texto.strip
    partes = []
    while resto.length > espaco
      corte = ponto_de_corte(resto, espaco)
      partes << resto[0...corte].strip
      resto = resto[corte..].strip
    end
    partes << resto
  end

  def ponto_de_corte(texto, espaco)
    janela = texto[0...espaco]
    fim_de_frase = janela.rindex(self.class::FIM_DE_FRASE)
    return fim_de_frase + 1 if fim_de_frase&.positive?

    janela.rindex(' ') || espaco
  end
end
