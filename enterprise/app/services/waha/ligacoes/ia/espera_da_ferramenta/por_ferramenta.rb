# #3642 A1 — a espera de cada nativa na ligação, numa tabela só (pelo slug da nativa; a HTTP do dono usa o padrão).
# `janela`: os segundos até a agente avisar que está demorando. A medida lenta no inventário de 11/12
# (docs/ligacoes-whatsapp/voz-cotacao/inventario-ferramentas.md) tem a dela, para a cotação normal nunca ouvir "está
# demorando"; sem medida, JANELA. `repete`: pode rodar de novo enquanto a anterior não voltou. Fora da tabela, repete só
# a que lê (Bound#escreve? falso); a que escreve mas só abre uma consulta nova declara aqui. A emissão nunca repete.
module Waha::Ligacoes::Ia::EsperaDaFerramenta::PorFerramenta
  MEDIDAS = {
    # cotação da Universal: p90 2,1 s, mas a cauda bateu os 40 s; cotar de novo só abre outra cotação.
    'cotar_seguro_viagem' => { janela: 20, repete: true },
    # compra; cancelando o carrinho anterior passa de 8 s. Repete sem duplicar só se a primeira voltou: nunca.
    'gerar_proposta_seguro_viagem' => { janela: 20, repete: false },
    # cotação da Justos: ~11 s no p90; cotar de novo pelo mesmo pedido é seguro (R6).
    'cotar_seguro_auto' => { janela: 20, repete: true },
    # proposta da Justos, sem amostra (perto da cotação). A Justos não cancela proposta: nunca repete.
    'gerar_proposta_seguro_auto' => { janela: 20, repete: false },
    # ~5 s no p90, o PDF chega a 13 s; antes da proposta, escolher de novo é seguro.
    'escolher_plano_seguro_auto' => { janela: 15, repete: true },
    # perguntar de novo só lê de novo; pedir de novo só manda o PDF de novo.
    'situacao_do_pagamento' => { repete: true },
    'segunda_via_do_voucher' => { repete: true }
  }.freeze

  module_function

  def janela(tool) = medida(tool)[:janela] || Waha::Ligacoes::Ia::EsperaDaFerramenta::JANELA

  # A que não pode rodar de novo enquanto não confirmar (Pendente#escreve).
  def escreve?(tool)
    repete = medida(tool)[:repete]
    repete.nil? ? (tool&.escreve? || false) : !repete
  end

  def medida(tool) = (tool&.native? && MEDIDAS[tool.slug]) || {}
end
