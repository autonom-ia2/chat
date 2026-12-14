json.id source.id
json.autonomia_agent_id source.autonomia_agent_id
# GAP (A) — grupo do material: 'knowledge' (o que ela sabe) | 'media' (o que ela envia). O FE
# renderiza a 2ª aba "O que ela pode enviar" filtrando por kind. NUNCA expõe instruction/scaffold.
json.kind source.kind
json.source_type source.source_type
json.reference source.reference
json.external_link source.external_link
json.file_attached source.file.attached?
json.status source.status
json.sync_status source.sync_status
json.error source.error
# #3532 — por que o material não está (ou está pela metade) no que o agente sabe, em código estável (Material::Motivo).
json.motivo Autonomia::Agents::Material::Motivo.de(source)
# Falha passageira: quando o material vai ser lido de novo, sozinho (nil se não vai).
json.nova_leitura_em source.nova_leitura_em&.iso8601
json.metadata do
  json.chunk_count source.metadata['chunk_count']
  json.byte_size source.metadata['byte_size']
  json.mime source.metadata['mime']
  # #1427 — "Lendo a página X de N…" ({ pagina, total }), só enquanto lê de verdade: material parado (lendo_agora? falso,
  # a tela oferece "Ler de novo") não mostra página. Só o OCR da Fase 2 grava.
  progresso = source.metadata[Autonomia::Agents::Source::PROGRESSO]
  json.progresso progresso if progresso.present? && source.lendo_agora?
  # #3543 — o site lido inteiro (páginas lidas, de fora, que não abriram, a nova tentativa). Contrato campo a campo no
  # topo de app/javascript/dashboard/routes/dashboard/autonomia/agentes/utils/siteLido.js. Ausente no site de antes.
  site = source.metadata['site']
  json.site site if site.present?
  # #3540 — o arquivo que traz o resto de outro, lido em parte ("Mandar o resto em outro arquivo"): o id daquele.
  continua_de = source.metadata[Autonomia::Agents::Source::CONTINUA_DE]
  json.continua_de continua_de if continua_de.present?
end
# Revisor v2: parecer da IA Revisora por fonte (nota/confiança/recomendação/resumo). NUNCA expõe a
# REVIEWER_INSTRUCTION. nil em fontes antigas / ainda não revisadas.
json.review do
  json.quality_score source.quality_score
  json.confidence source.confidence
  json.status source.review_status
  json.label source.review_label
  json.reason source.review_reason
  json.summary source.review_summary
  # #3532 — o que o cliente costuma perguntar e o material não traz (códigos de Source::ITENS_QUE_FALTAM).
  json.faltou Array(source.metadata[Autonomia::Agents::Source::FALTOU])
  json.reviewed_at source.reviewed_at
end
json.synced_at source.synced_at
json.created_at source.created_at
json.updated_at source.updated_at
