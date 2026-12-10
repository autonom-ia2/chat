# Os formatos que a base do agente recebe e o teto do anexo, incluídos em Autonomia::Agents::Source: quem lê
# Source::SOURCE_TYPES, Source::FOTO, Source::MAX_FILE_BYTES ou Source::ALLOWED_CONTENT_TYPES continua lendo dali.
# #1431 (PR 2b #3536) — o CSV e o PowerPoint entram na base.
module Autonomia::Agents::Source::Formatos
  # #1426 — `foto`: a foto mandada na criação, lida por OCR (Processors::Foto) e revisada como os outros.
  FOTO = 'foto'.freeze
  SOURCE_TYPES = (%w[link pdf xlsx csv docx pptx json txt md] + [FOTO]).freeze
  # Teto de tamanho do ANEXO comprimido (defesa contra upload gigante / zip-bomb). O cap do tamanho DESCOMPRIMIDO de
  # docx/xlsx/pptx é aplicado no processor. O CSV chega como text/csv ou, do Windows, como application/vnd.ms-excel.
  MAX_FILE_BYTES = 25.megabytes
  ALLOWED_CONTENT_TYPES = %w[
    application/pdf
    application/vnd.openxmlformats-officedocument.spreadsheetml.sheet
    application/vnd.openxmlformats-officedocument.wordprocessingml.document
    application/vnd.openxmlformats-officedocument.presentationml.presentation
    application/json text/plain text/markdown text/x-markdown application/octet-stream
    text/csv application/csv application/vnd.ms-excel
  ].freeze
end
