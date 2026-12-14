# O OCR da base (tesseract, pt-BR), num lugar só: o PDF escaneado lê cada página rasterizada por aqui, e a foto da criação
# (#1426) lê a própria imagem.
#
# #1426 (revisão adversarial) — o tesseract roda com tempo máximo e com teto de saída. Ele é chamado direto (sem shell),
# num grupo de processos próprio: estourado o tempo, ou passada a saída do teto, o grupo inteiro é encerrado e esperado,
# sem processo órfão segurando a fila. Quem chama confere antes que o arquivo é imagem (FotoConferida); o tesseract trata
# texto como lista de arquivos.
module Autonomia::Agents::Knowledge::Processors::Ocr
  IDIOMA = 'por'.freeze
  TEMPO_MAXIMO = 60 # segundos por imagem: uma foto de cardápio leva 2 a 10 s; um minuto já é sinal de problema.
  # Uma página A4 densa dá 3 a 5 KB de texto; 1 MB é mais de 200 páginas dessas. Acima disso não é leitura de foto.
  TETO_DA_SAIDA = 1.megabyte
  # #3535 — o hOCR (a posição de cada palavra e a altura da letra de cada linha) é umas 30 vezes o texto: a página A4 do
  # escaneado da régua dá ~90 KB. 4 MB cobrem a página A3 mais densa com folga.
  TETO_DO_HOCR = 4.megabytes

  # Sem o tesseract na máquina: o OCR não está disponível para nenhum arquivo.
  class Indisponivel < StandardError; end
  # O tesseract recusou o arquivo, estourou o tempo (#1426: falha deste arquivo, não da máquina; no PDF a página é
  # pulada) ou devolveu mais texto do que o teto.
  class Falhou < StandardError; end

  module_function

  def ler(caminho, tempo: TEMPO_MAXIMO)
    rodar(caminho, tempo: tempo, teto: TETO_DA_SAIDA)
  end

  # #3535 — a mesma leitura em hOCR: o texto com a caixa de cada palavra, a linha de base e a altura da letra de cada linha
  # (Processors::OcrLinhas). Uma passada do tesseract só, o mesmo tempo da leitura em texto.
  def ler_hocr(caminho, tempo: TEMPO_MAXIMO)
    rodar(caminho, 'hocr', tempo: tempo, teto: TETO_DO_HOCR)
  end

  def rodar(caminho, *formato, tempo:, teto:)
    Open3.popen2('tesseract', caminho.to_s, 'stdout', '-l', IDIOMA, *formato, err: File::NULL, pgroup: true) do |entrada, saida, espera|
      entrada.close
      leitura = Thread.new { ler_com_teto(saida, espera.pid, teto) }
      encerrar!(espera, leitura) unless espera.join(tempo)
      texto = leitura.value
      raise Falhou, 'tesseract_saida_grande' if texto.bytesize > teto
      raise Falhou, "tesseract_exit_#{espera.value.exitstatus}" unless espera.value.success?

      texto
    end
  rescue Errno::ENOENT
    raise Indisponivel, 'tesseract_missing'
  end

  # Lê até um byte além do teto; passou, encerra o tesseract na hora (ele ficaria parado no cano cheio até o tempo).
  def ler_com_teto(saida, pid, teto)
    texto = saida.read(teto + 1).to_s
    matar(pid) if texto.bytesize > teto
    texto
  end

  def encerrar!(espera, leitura)
    matar(espera.pid)
    espera.join
    leitura.join
    raise Falhou, 'tesseract_timeout'
  end

  def matar(pid)
    Process.kill('KILL', -pid)
  rescue Errno::ESRCH
    nil
  end
end
