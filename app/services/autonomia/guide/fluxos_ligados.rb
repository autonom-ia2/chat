# A base do Guia sem os fluxos do que está desligado na instalação (#3960): o Guia não ensina a abrir uma tela que não
# existe. O texto muda com a chave, e a versão da base (`Seed.kb_version`) muda junto, então os Guias se atualizam.
module Autonomia::Guide::FluxosLigados
  CAMPO = '- depende_de:'.freeze
  CABECALHO = '### '.freeze

  # Com tudo ligado, devolve o texto igual, byte a byte.
  def self.do_arquivo(caminho)
    blocos = File.read(caminho).lines.slice_before { |linha| linha.start_with?(CABECALHO) }
    blocos.select { |bloco| ::Autonomia::ChavesDaInstalacao.ligada?(dependencia(bloco)) }.flatten.join
  end

  # Um fluxo só, como ele fica gravado na base do Guia.
  def self.ligado?(fluxo)
    ::Autonomia::ChavesDaInstalacao.ligada?(dependencia(fluxo.lines))
  end

  def self.dependencia(bloco)
    bloco.find { |linha| linha.start_with?(CAMPO) }&.delete_prefix(CAMPO)&.strip
  end
end
