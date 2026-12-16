# #3642 A1 — a espera de cada nativa na ligação, numa tabela só (pelo slug da nativa; a HTTP do dono usa o padrão).
# `janela`: os segundos até a agente avisar que está demorando. A medida lenta no inventário de 11/12
# (docs/ligacoes-whatsapp/voz-cotacao/inventario-ferramentas.md) tem a dela, para a cotação normal nunca ouvir "está
# demorando"; sem medida, JANELA. `repete`: pode rodar de novo enquanto a anterior não voltou. Fora da tabela, repete só
# a que lê (Bound#escreve? falso). A cotação e a escolha do plano não repetem: a anterior que terminasse depois viraria a
# cotação vigente (a última gravada) com os dados velhos. A emissão nunca repete.
module Waha::Ligacoes::Ia::EsperaDaFerramenta::PorFerramenta
  MEDIDAS = {
    # cotação da Universal: p90 2,1 s, mas a cauda bateu os 40 s.
    'cotar_seguro_viagem' => { janela: 20 },
    # compra; cancelando o carrinho anterior passa de 8 s.
    'gerar_proposta_seguro_viagem' => { janela: 20 },
    # cotação da Justos: ~11 s no p90.
    'cotar_seguro_auto' => { janela: 20 },
    # proposta da Justos, sem amostra (perto da cotação); a Justos não cancela proposta.
    'gerar_proposta_seguro_auto' => { janela: 20 },
    # ~5 s no p90, mas o PDF da Justos chega a 13 s.
    'escolher_plano_seguro_auto' => { janela: 15 },
    # Akad, medido na homologação: cadastro e análise ~13 s; cotação com tudo ~20 s; emissão ~12 s.
    # o edital inteiro passa pelo modelo: um de 100 páginas leva uns 25 s.
    'ler_edital_garantia' => { janela: 25 },
    'conferir_empresa_garantia' => { janela: 15 },
    'cotar_seguro_garantia' => { janela: 25 },
    'emitir_seguro_garantia' => { janela: 25 },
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
