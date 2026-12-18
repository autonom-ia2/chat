# UM PDF DO EDITAL, DO CONTRATO OU DA DECISÃO (#3967), aberto página a página, sem IA. O texto sai pelo `pdftotext` (poppler, já na
# imagem de produção): o edital de 400 páginas abre em segundos, enquanto o leitor da base (pdf-reader) leva ~0,1 s por página, e o
# cliente está esperando. Escaneado, no todo ou em parte: o PDF inteiro vai ao modelo, que lê a imagem, até MAX_ESCANEADAS páginas. O
# escaneado em parte que passa disso segue só com o texto, e a leitura sai como incompleta.
#
# Os programas são chamados direto, sem shell, num grupo de processos próprio, com tempo máximo e teto de saída (o mesmo cuidado do
# tesseract, `Processors::Ocr`). O conteúdo é do cliente: nunca vai a log nem a mensagem de erro.
class Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Arquivo
  Ocr = Autonomia::Agents::Knowledge::Processors::Ocr
  Rasterizacao = Autonomia::Agents::Knowledge::Processors::Rasterizacao

  # Não dá para ler: não é PDF, tem senha, está quebrado, é grande demais ou é um escaneado comprido.
  class Ilegivel < StandardError; end

  MAX_BYTES = 25.megabytes
  MAX_PAGINAS = 600
  TETO_DO_TEXTO = 8.megabytes
  TEMPO = 20
  # Menos que isto no arquivo inteiro é PDF escaneado (um carimbo ou o número da página ainda podem ter texto).
  MINIMO_DE_TEXTO = 200
  # Acima desta parte das páginas sem texto, há páginas escaneadas no meio (a capa ou um verso em branco não contam).
  PAGINAS_VAZIAS = 0.1
  # Página com menos letras que isto e uma imagem grande é página escaneada, mesmo com o carimbo da assinatura digital em texto.
  POUCO_TEXTO = 400
  # Em pontos: um logotipo fica abaixo, a página escaneada em baixa resolução, acima.
  IMAGEM_GRANDE = 250_000
  # Uma página comum tem até ~10 mil letras. Acima disto, o resto da página fica de fora.
  MAX_DA_PAGINA = 100_000
  MAX_ESCANEADAS = 60
  MAX_BYTES_ESCANEADO = 15.megabytes
  TIPO = 'application/pdf'.freeze
  FIM_DA_PAGINA = "\f".freeze

  # `paginas`: o texto de cada uma, na ordem (vazio na escaneada). `data_url`: só no que vai como imagem.
  attr_reader :nome, :paginas, :data_url

  # O blob do anexo é um PDF? Pelo tipo ou, quando ele chega genérico, pelo nome. O conteúdo é conferido ao abrir.
  def self.do_tipo?(blob)
    blob.content_type.to_s.downcase.start_with?(TIPO) || blob.filename.to_s.downcase.end_with?('.pdf')
  end

  def initialize(caminho, nome)
    @nome = nome.to_s.dup.force_encoding('UTF-8').scrub('').squish.first(120)
    raise Ilegivel, 'grande_demais' if File.size(caminho) > MAX_BYTES
    raise Ilegivel, 'nao_e_pdf' unless Rasterizacao.pdf?(caminho)

    @paginas = separar(texto(caminho))
    ler_a_imagem(caminho) if sem_texto? || paginas.count(&:empty?) > paginas.size * PAGINAS_VAZIAS || pagina_escaneada?(caminho)
  end

  def escaneado?
    !data_url.nil?
  end

  # Ficou alguma parte do arquivo sem ler?
  def incompleto?
    @incompleto || paginas.size >= MAX_PAGINAS
  end

  def inspect
    "#<#{self.class.name} paginas=#{paginas&.size}>"
  end

  private

  # O `pdftotext` fecha cada página com a marca. O -1 guarda as páginas vazias do fim: num escaneado, são todas.
  def separar(texto)
    pedacos = texto.force_encoding('UTF-8').scrub('').unicode_normalize(:nfc).split(FIM_DA_PAGINA, -1)
    pedacos.pop if pedacos.last.blank?
    pedacos.map { |pagina| cortar(pagina.lines.map(&:squish).reject(&:empty?).join("\n")) }
  end

  def cortar(pagina)
    @incompleto = true if pagina.length > MAX_DA_PAGINA
    pagina.first(MAX_DA_PAGINA)
  end

  def sem_texto?
    paginas.sum(&:length) < MINIMO_DE_TEXTO
  end

  # Uma só, no meio de um edital em texto, pode ser a que exige a garantia. Sem conseguir listar as imagens, vale como escaneada.
  def pagina_escaneada?(caminho)
    curtas = paginas.each_index.select { |indice| paginas[indice].length < POUCO_TEXTO }
    curtas.any? && curtas.intersect?(com_imagem_grande(caminho))
  rescue Ilegivel
    true
  end

  # Cada linha do `pdfimages -list`, depois das duas do cabeçalho: página, número, tipo, largura, altura…
  def com_imagem_grande(caminho)
    linhas = rodar('pdfimages', '-list', '-l', MAX_PAGINAS.to_s, caminho.to_s).lines.drop(2).map(&:split)
    por_pagina = linhas.group_by { |linha| linha[0].to_i - 1 }
    por_pagina.select { |_indice, imagens| imagens.sum { |imagem| imagem[3].to_i * imagem[4].to_i } >= IMAGEM_GRANDE }.keys
  end

  def ler_a_imagem(caminho)
    if File.size(caminho) <= MAX_BYTES_ESCANEADO && paginas.size <= MAX_ESCANEADAS
      @data_url = "data:#{TIPO};base64,#{Base64.strict_encode64(File.binread(caminho))}"
    else
      raise Ilegivel, 'escaneado_grande' if sem_texto?

      @incompleto = true
    end
  end

  def texto(caminho)
    rodar('pdftotext', '-enc', 'UTF-8', '-l', MAX_PAGINAS.to_s, caminho.to_s, '-')
  end

  def rodar(*comando)
    Open3.popen2(*comando, err: File::NULL, pgroup: true) do |entrada, saida, espera|
      entrada.close
      leitura = Thread.new { Ocr.ler_com_teto(saida, espera.pid, TETO_DO_TEXTO) }
      encerrar!(espera, leitura) unless espera.join(TEMPO)
      lido = leitura.value
      raise Ilegivel, 'texto_grande_demais' if lido.bytesize > TETO_DO_TEXTO
      raise Ilegivel, 'nao_abriu' unless espera.value.success?

      lido
    end
  rescue Errno::ENOENT
    raise Ilegivel, 'sem_poppler'
  end

  def encerrar!(espera, leitura)
    Ocr.matar(espera.pid)
    espera.join
    leitura.join
    raise Ilegivel, 'demorou'
  end
end
