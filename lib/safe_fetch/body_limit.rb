# O teto do corpo de uma resposta, em bytes: `max_bytes`, ou, sem ele, o MAXIMUM_FILE_UPLOAD_SIZE da instalação (o mesmo do
# Attachment#validate_file_size). #3541: `by_content_type` ({ prefixo do Content-Type => bytes }) dá um teto próprio à
# resposta cujo tipo começa com o prefixo (a página com o dela, o arquivo com o de `max_bytes`), conferido no Content-Length
# anunciado e durante o download.
class SafeFetch::BodyLimit
  def initialize(max_bytes:, by_content_type:)
    @max_bytes = max_bytes
    @by_content_type = by_content_type.to_h.transform_keys { |prefix| prefix.to_s.downcase }
  end

  def effective
    @effective ||= @max_bytes || default
  end

  # O teto da resposta com este Content-Type (já normalizado: minúsculo, sem parâmetros).
  def for(content_type)
    @by_content_type.find { |prefix, _bytes| content_type.to_s.start_with?(prefix) }&.last || effective
  end

  private

  def default
    limit_mb = GlobalConfigService.load('MAXIMUM_FILE_UPLOAD_SIZE', SafeFetch::DEFAULT_MAX_BYTES_FALLBACK_MB).to_i
    limit_mb = SafeFetch::DEFAULT_MAX_BYTES_FALLBACK_MB if limit_mb <= 0
    limit_mb.megabytes
  end
end
