# A lista das coberturas como o agente a lê: uma linha para cada uma, até onde cabe.
module Carteira::SegurosParaOAgente::Lista
  SEGUROS = Carteira::SegurosParaOAgente

  module_function

  # lidas: { 'linhas' => [...], 'incompleta' => true } (Carteira::Coberturas.de). espaco: em caracteres.
  def que_cabe(lidas, espaco)
    linhas = em_ordem(lidas['linhas'], espaco).map { |linha| em_texto(linha) }
    tamanho = 0
    cabem = linhas.take_while { |linha| (tamanho += linha.length) <= espaco }
    lidas['incompleta'] || cabem.size < linhas.size ? cabem + [SEGUROS::HA_MAIS_COBERTURAS] : cabem
  end

  # Quando não cabem todas, as que têm telefone vêm primeiro: é o que o cliente precisa na emergência, e na apólice elas
  # costumam ser as últimas.
  def em_ordem(linhas, espaco)
    return linhas if linhas.sum { |linha| em_texto(linha).length } <= espaco

    linhas.partition { |linha| linha['telefone'] }.flatten(1)
  end

  def em_texto(linha)
    valores = linha.slice(*Carteira::Coberturas::Perguntar::VALORES).map { |nome, valor| "#{nome}: #{valor}" }
    a_conferir = Array(linha['conferir']).map { |nome| "#{nome}: #{SEGUROS::A_CONFERIR}" }
    [linha['nome'], ('NÃO contratada' unless linha['contratada']), *valores, *a_conferir].compact.join(' | ')
  end
end
