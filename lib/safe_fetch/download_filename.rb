# Upstream #16788: the file name of a download comes percent-decoded. A name that does not decode to valid text, or
# that carries a control character, keeps the raw form (no regex, #3617).
class SafeFetch::DownloadFilename
  def self.from(uri)
    raw = File.basename(uri.path)
    decoded = URI.decode_uri_component(raw)
    decoded.valid_encoding? && decoded.each_char.none? { |char| control_character?(char) } ? decoded : raw
  end

  def self.control_character?(char)
    code = char.ord
    code < 32 || (127..159).cover?(code)
  end
  private_class_method :control_character?
end
