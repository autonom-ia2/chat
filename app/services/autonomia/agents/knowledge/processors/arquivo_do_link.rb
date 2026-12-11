# #3541 — o link que leva a um PDF, Word ou planilha é lido como se a pessoa tivesse mandado o arquivo. O tipo sai dos
# BYTES baixados (Marcel, pela assinatura do formato), nunca do nome nem só do Content-Type, que muitos servidores
# mandam errado (PDF como application/octet-stream, planilha como application/zip).
#
# O processador do formato recebe a própria fonte embrulhada: `source_type` é o tipo lido e `file` entrega os bytes
# já baixados e conferidos; o resto (conta, agente, blocos, seções, páginas de fora, progresso) é a fonte de verdade.
# Nada vai para o ActiveStorage, e a fonte continua `link` (reler e corrigir o endereço seguem iguais).
class Autonomia::Agents::Knowledge::Processors::ArquivoDoLink < SimpleDelegator
  TIPOS = {
    'application/pdf' => 'pdf',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document' => 'docx',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' => 'xlsx',
    # #3536 (PR 2b) — a apresentação passa a ser material da base, pela tela e pelo link.
    'application/vnd.openxmlformats-officedocument.presentationml.presentation' => 'pptx'
  }.freeze

  # O arquivo do link, no formato que os processadores leem de `@source.file`.
  Anexo = Struct.new(:bytes) do
    def attached?
      true
    end

    # Com bloco, em pedaços, como o ActiveStorage (Base#with_tempfile).
    def download(&)
      return bytes unless block_given?

      Autonomia::Agents::Knowledge::Processors::Base.em_pedacos(StringIO.new(bytes), &)
    end
  end

  # 'pdf', 'docx', 'xlsx', 'pptx' ou nil (página, vídeo, zip comum, qualquer outra coisa).
  def self.tipo(io)
    io.rewind
    TIPOS[Marcel::MimeType.for(io).to_s]
  ensure
    io.rewind
  end

  # Lê o arquivo com o processador do formato e devolve o texto, como no envio pela tela.
  def self.ler(source, tipo, bytes)
    Autonomia::Agents::Knowledge::Processors::Dispatcher::MAP.fetch(tipo).new(new(source, tipo, bytes)).extract
  end

  def initialize(source, tipo, bytes)
    super(source)
    @tipo = tipo
    @anexo = Anexo.new(bytes)
  end

  def source_type
    @tipo
  end

  def file
    @anexo
  end
end
