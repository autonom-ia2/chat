# OS PLANOS de uma cotação do Seguro Auto Justos (#3273). Cada plano guardado na cotação (`CotacaoDeAuto#planos`) é
# `{ 'chave', 'nome', 'selecao', 'precos', 'ajustes' }`; aqui nascem as chaves e o que o modelo lê de cada um.
#
# Chaves: os três planos prontos da Justos por igualdade exata do `name` (`roubo_e_furto`, `terceiros`, `completo`;
# nome desconhecido vira `plano_N` pela posição), o `personalizado` (coberturas que o cliente pediu na cotação) e as
# simulações `ajuste_1`, `ajuste_2`... (no máximo 10 guardadas; a mais velha sai, menos a gravada/escolhida pelo
# cliente, e o número nunca se repete).
#
# Dos `plans[]` da cotação só se leem `name` e `coverages_selected`: `price` e `annual_price` são o preço MENSAL (e o
# mensal × 12). O preço de cada plano vem sempre de `Precos.de`.
module Autonomia::Agents::Tools::Native::SeguroAuto::PlanosDoAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  SeguroViagem = Autonomia::Agents::Tools::Native::SeguroViagem

  CHAVES = { 'Roubo e Furto' => 'roubo_e_furto', 'Roubo e Furto + Terceiros' => 'terceiros', 'Completo' => 'completo' }.freeze
  COMPLETO = 'completo'.freeze
  PERSONALIZADO = 'personalizado'.freeze
  PREFIXO_DO_AJUSTE = 'ajuste_'.freeze
  MAXIMO_DE_AJUSTES = 10

  module_function

  # -> [{ 'chave', 'nome', 'selecao' }] dos `plans` da resposta de `Justos::Cliente#cotar`, na ordem da Justos.
  def prontos(cotacao_resposta)
    Array(cotacao_resposta.to_h['plans']).each_with_index.map do |plano, indice|
      plano = plano.to_h
      { 'chave' => chave_do_pronto(plano['name'], indice), 'nome' => plano['name'],
        'selecao' => plano['coverages_selected'].to_h.dup }
    end
  end

  # Nome que a Justos ainda não usava vira `plano_N` e fica no log (o nome do plano não é dado pessoal), para entrar em
  # `CHAVES` depois.
  def chave_do_pronto(nome, indice)
    CHAVES.fetch(nome) do
      Rails.logger.warn("[autonomia][seguro_auto] plano_pronto_desconhecido indice=#{indice} nome=#{nome}")
      "plano_#{indice + 1}"
    end
  end

  # O que vai ao modelo de cada plano guardado (sem a seleção crua nem o preço em número).
  def resumo(planos, opcoes)
    Array(planos).map { |plano| resumo_do_plano(plano, opcoes) }
  end

  # -> { 'plano', 'nome', 'preco_anual', 'a_vista', 'parcelado' => [{ 'de', 'ate', 'total', 'parcela' }], 'coberturas' }.
  # Plano sem preço é resposta incompleta (nunca "R$ 0,00" nem `KeyError`): `indisponivel`, como `Precos.de`.
  def resumo_do_plano(plano, opcoes)
    precos = plano['precos']
    Autonomia::Seguradoras::Justos::Recortes.indisponivel! unless precos.is_a?(Hash)

    { 'plano' => plano['chave'], 'nome' => plano['nome'], 'preco_anual' => SeguroViagem::Dinheiro.brl(precos.fetch('total')),
      'a_vista' => SeguroViagem::Dinheiro.brl(precos.fetch('a_vista')), 'parcelado' => parcelado(precos),
      'coberturas' => SeguroAuto::RotulosDoAuto.da_selecao(plano['selecao'], opcoes) }
  end

  def parcelado(precos)
    precos.fetch('faixas').map do |faixa|
      { 'de' => faixa['de'], 'ate' => faixa['ate'], 'total' => SeguroViagem::Dinheiro.brl(faixa.fetch('total')),
        'parcela' => SeguroViagem::Dinheiro.brl(faixa.fetch('parcela')) }
    end
  end

  # -> [planos novos, chave]: a simulação entra como `ajuste_N` (N = o maior número já usado + 1) e, passando de 10
  # simulações, a mais velha sai. `preservar` é a chave do plano gravado/escolhido (`cotacao.gravado['chave']`): esse
  # nunca sai, para `manter_plano` e `escolher` acharem o plano do cliente. A lista recebida não muda.
  def com_ajuste(planos, plano, preservar: nil)
    chave = "#{PREFIXO_DO_AJUSTE}#{numeros_de_ajuste(planos).max.to_i + 1}"
    novos = Array(planos) + [plano.merge('chave' => chave)]
    ajustes = novos.select { |guardado| ajuste?(guardado['chave']) }
    removiveis = ajustes.reject { |guardado| guardado['chave'] == preservar }
    excesso = removiveis.first([ajustes.size - MAXIMO_DE_AJUSTES, 0].max)
    [novos - excesso, chave]
  end

  def ajuste?(chave)
    chave.to_s.start_with?(PREFIXO_DO_AJUSTE)
  end

  def numeros_de_ajuste(planos)
    Array(planos).filter_map do |plano|
      chave = plano['chave'].to_s
      Integer(chave.delete_prefix(PREFIXO_DO_AJUSTE), 10, exception: false) if ajuste?(chave)
    end
  end
end
