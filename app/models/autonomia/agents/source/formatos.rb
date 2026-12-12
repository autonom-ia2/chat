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
  # #3540 — Word, PowerPoint e planilha têm teto de leitura em qualquer conta (5 milhões de caracteres, ou 50 MB
  # descomprimidos) e aceitam 50 MB. O PDF também (PR 3), com a gravação dos trechos em lotes: o pico da leitura vem das
  # páginas (até 1000), não do peso do arquivo. Medido no M4, 1000 páginas de tabela densa: 468 MB num PDF de 7 MB e
  # 496 MB num de 50 MB (as fotos pesam, mas não viram texto). O texto (txt, md, json, csv) fica em 25 MB. A tela confere o
  # mesmo pela extensão (utils/pagina.js, tetoEmMb), mas a regra é esta.
  MAX_FILE_BYTES_COM_TETO = 50.megabytes
  COM_TETO_DE_LEITURA = %w[docx pptx xlsx pdf].freeze

  def self.teto_do_arquivo(source_type)
    COM_TETO_DE_LEITURA.include?(source_type.to_s) ? MAX_FILE_BYTES_COM_TETO : MAX_FILE_BYTES
  end

  # A mensagem da recusa (com o teto do formato, em MB) ou nil.
  def self.recusa_de_tamanho(source_type, bytes)
    teto = teto_do_arquivo(source_type)
    I18n.t('autonomia.source.arquivo_grande', mb: teto / 1.megabyte) if bytes > teto
  end
  ALLOWED_CONTENT_TYPES = %w[
    application/pdf
    application/vnd.openxmlformats-officedocument.spreadsheetml.sheet
    application/vnd.openxmlformats-officedocument.wordprocessingml.document
    application/vnd.openxmlformats-officedocument.presentationml.presentation
    application/json text/plain text/markdown text/x-markdown application/octet-stream
    text/csv application/csv application/vnd.ms-excel
  ].freeze
end
