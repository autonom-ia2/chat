require 'base64'
require 'digest'
require 'stringio'

# PDFs temporarios do simulador: bytes conferidos na entrada, leitura somente no worker.
# Nao cria Source, anexo ou embedding. O pedido expira no Redis em ate 30 minutos.
class Autonomia::Agents::DocumentosDoTeste
  MAX_PAGES = 20
  MAX_BYTES = Autonomia::Agents::Config::MAX_DOCUMENT_BYTES
  MAX_FILES = Autonomia::Agents::Config::MAX_DOCUMENTS_PER_MESSAGE
  MAX_BASE64 = ((MAX_BYTES + 2) / 3) * 4
  PREFIX = 'data:application/pdf;base64,'.freeze
  attr_reader :files, :error

  def initialize(documents)
    @files = []
    @error = nil
    return if documents.nil?
    return refuse('documento_tipo') unless documents.is_a?(Array)
    return refuse('documento_muitos') if documents.size > MAX_FILES

    total = 0
    documents.each do |document|
      file, size = checked_file(document)
      return if error

      total += size
      return refuse('documento_tamanho') if total > MAX_BYTES

      @files << file
    end
  end

  def recusa
    I18n.t("autonomia.teste.#{error}", max: MAX_FILES, pages: MAX_PAGES) if error
  end

  # Sem OCR ou rasterizacao. Um PDF escaneado pede uma foto, em vez de pagar IA ou
  # prender o worker lendo centenas de paginas. Nenhum erro inclui texto do arquivo.
  def extract
    return [] if error || files.empty?

    require 'pdf-reader'
    files.map do |file|
      document = extract_file(file)
      return [] if error

      document
    end
  rescue StandardError
    refuse('documento_ilegivel')
    []
  end

  private

  def checked_file(document)
    document = document.symbolize_keys if document.is_a?(Hash)
    return refuse('documento_tipo') unless valid_descriptor?(document)

    encoded = document[:data_url].delete_prefix(PREFIX)
    return refuse('documento_tamanho') if encoded.bytesize > MAX_BASE64

    bytes = Base64.strict_decode64(encoded)
    return refuse('documento_tipo') unless bytes.start_with?('%PDF-')

    [{ name: document[:name], data_url: document[:data_url] }, bytes.bytesize]
  rescue ArgumentError
    refuse('documento_tipo')
  end

  def extract_file(file)
    bytes = Base64.strict_decode64(file.fetch(:data_url).delete_prefix(PREFIX))
    reader = PDF::Reader.new(StringIO.new(bytes))
    return refuse('documento_paginas') if reader.page_count > MAX_PAGES

    text = extract_text(reader)
    return refuse('documento_ilegivel') if text.blank?

    { name: file.fetch(:name), text: text, checksum: Digest::SHA256.hexdigest(bytes) }
  end

  def extract_text(reader)
    text = +''
    reader.pages.each do |page|
      text << page.text << "\n"
      break if text.length >= Autonomia::Agents::Config::MAX_DOCUMENT_CHARS
    end
    text = text.unicode_normalize(:nfc).strip
    Autonomia::Agents::Config.truncate_text(text, Autonomia::Agents::Config::MAX_DOCUMENT_CHARS)
  end

  def valid_descriptor?(document)
    return false unless document.is_a?(Hash) || document.is_a?(ActionController::Parameters)
    return false unless document.keys.map(&:to_s).sort == %w[data_url name]

    name = document[:name]
    url = document[:data_url]
    name.is_a?(String) && name.present? && name.bytesize <= 255 && !name.match?(/[[:cntrl:]]/) &&
      url.is_a?(String) && url.start_with?(PREFIX)
  end

  def refuse(error)
    @error = error
    @files = []
  end
end
