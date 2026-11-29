# UMA SIMULAÇÃO sobre um plano da cotação de auto (#3273, T13): as coberturas que o cliente quer trocar sobre a seleção
# do plano base (`CoberturasPedidas`, só igualdade de slug), o preço ANUAL dela no `POST /pricing` (`Precos.de`, R2) e a
# simulação guardada como `ajuste_N` nos planos da cotação. Só lê na Justos: nenhum PUT, nenhum PDF (o plano escolhido
# vai à Justos pela `escolher_plano_seguro_auto`). Repetível no turno (`escreve?` falso na ferramenta, R-P21).
#
# REPETIDA (T13 correção 1): a seleção que algum plano da cotação já tem (a mesma simulação de novo, ou coberturas que
# não mudam a base) devolve esse plano, com os ajustes deste pedido, sem chamar a Justos nem criar `ajuste_N`: senão a
# repetição empurraria as simulações úteis para fora do limite de 10.
#
# ORDEM (contrato T9): o preço primeiro, fora de transação; só com o preço a simulação entra nos planos, sob o lock de uma
# cópia lida do banco (R-P20, lição D4-31), sem rede dentro. Plano sem preço nunca entra. Passando de 10 simulações a
# mais velha sai, menos a do plano gravado (`PlanosDoAuto.com_ajuste(preservar:)`), para `escolher` e `manter_plano`
# ainda o acharem.
#
# FALHAS: o 4xx no preço é a Justos recusando esta combinação de coberturas para este carro (como o personalizado da
# cotação, T12 correção 1): nada é guardado e quem chama avisa o modelo (`nil`). O resto do `Justos::Cliente::Erro` sobe
# (a ferramenta trata em `FalhasDoAuto`); o lock que não vem a tempo (`QueryCanceled`, `LockWaitTimeout`) é
# `INDISPONIVEL`, como na `Gravacao`.
class Autonomia::Agents::Tools::Native::SeguroAuto::SimulacaoDoAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Erro = Autonomia::Seguradoras::Justos::Cliente::Erro
  Codigos = Autonomia::Seguradoras::Justos::Codigos
  SUFIXO_DO_NOME = ' ajustado'.freeze

  def initialize(cliente:, cotacao:)
    @cliente = cliente
    @cotacao = cotacao
  end

  # -> [a cotação gravada, o plano guardado (`{ 'chave' => 'ajuste_N', 'nome', 'selecao', 'precos', 'ajustes' }`)], ou nil
  # quando a Justos recusou a combinação. Com a seleção já num plano da cotação: [a cotação, esse plano]. `base`: o plano
  # da cotação; `pedidos`: o objeto `coberturas` da ferramenta.
  def simular(base, pedidos)
    selecao, ajustes = SeguroAuto::CoberturasPedidas.aplicar(opcoes: @cotacao.opcoes, base: base['selecao'], pedidos: pedidos)
    existente = @cotacao.planos.find { |plano| plano['selecao'] == selecao }
    return [@cotacao, existente.merge('ajustes' => ajustes)] if existente

    precos = preco(selecao)
    return if precos.nil?

    guardar({ 'nome' => "#{base['nome']}#{SUFIXO_DO_NOME}", 'selecao' => selecao, 'precos' => precos, 'ajustes' => ajustes })
  end

  private

  def preco(selecao)
    SeguroAuto::Precos.de(@cliente.precificar(@cotacao.quote_id, selecao))
  rescue Erro => e
    raise unless e.codigo == Codigos::PEDIDO_INVALIDO

    nil
  end

  def guardar(plano)
    travada = Autonomia::Agents::CotacaoDeAuto.find(@cotacao.id)
    chave = nil
    travada.with_lock do
      planos, chave = SeguroAuto::PlanosDoAuto.com_ajuste(travada.planos, plano, preservar: travada.gravado.to_h['chave'])
      travada.update!(planos: planos)
    end
    [travada, travada.plano(chave)]
  rescue *SeguroAuto::Gravacao::LOCK_NAO_VEIO
    Rails.logger.warn("[autonomia][seguro_auto] simulacao_sem_lock conv=#{@cotacao.conversation_id} cotacao=#{@cotacao.id}")
    raise Erro, Codigos::INDISPONIVEL
  end
end
