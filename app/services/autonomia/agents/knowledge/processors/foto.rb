# #1426 (tema 4) — a foto mandada na criação, como material da base: o texto dela sai pelo mesmo OCR do PDF escaneado
# (Processors::Ocr). Sem texto legível volta vazio, e a ingestão marca o material como não lido.
#
# Antes do OCR, os bytes são conferidos de novo (FotoConferida: tipo pelo conteúdo, tamanho, animação e pixels): o
# tesseract nunca recebe o que não for imagem. Um download só: o arquivo temporário recebe os mesmos bytes conferidos,
# com a extensão do tipo detectado neles. Sem o OCR na máquina, falha com `foto_ocr_unavailable`; o tesseract que recusa
# a foto ou estoura o tempo dá `foto_ocr_failed`.
#
# #3535 — o OCR devolve a posição (hOCR) e a foto passa pelo mesmo caminho do PDF escaneado (OcrLinhas, PdfParagrafos,
# PdfBlocos, PdfTabelas): o texto em parágrafos e os blocos ao corte por seção, atrás da flag do PDF. A tabela de preço
# fotografada sai fileira por fileira, com o título da coluna quando a coluna fica alinhada. A foto não tem medida de
# página: a posição fica em pixels (as regras medem em letras e em espaços de linha, não em pontos).
class Autonomia::Agents::Knowledge::Processors::Foto < Autonomia::Agents::Knowledge::Processors::Base
  include Autonomia::Agents::Knowledge::Processors::PdfParagrafos
  include Autonomia::Agents::Knowledge::Processors::PdfBlocos
  include Autonomia::Agents::Knowledge::Processors::PdfTabelas

  OCR = Autonomia::Agents::Knowledge::Processors::Ocr
  LINHAS = Autonomia::Agents::Knowledge::Processors::OcrLinhas
  EXTENSOES = { 'image/png' => '.png', 'image/jpeg' => '.jpg', 'image/gif' => '.gif', 'image/webp' => '.webp' }.freeze

  def extract
    bytes = download_bytes.b
    problema = Autonomia::Agents::Knowledge::FotoConferida.problema(bytes)
    raise ExtractionError, "foto_invalida: #{problema}" if problema

    extensao = EXTENSOES.fetch(Marcel::MimeType.for(StringIO.new(bytes)))
    hocr = with_tempfile(bytes: bytes, extensao: extensao) { |caminho| OCR.ler_hocr(caminho) }
    lida = LINHAS.da_pagina(hocr, por_ponto: 1.0)
    linhas = LINHAS.do_documento([lida[:linhas]])
    folhas = [lida[:folha]]
    texto = textos_das_linhas(linhas, folhas) { '' }.join.strip
    entregar_blocos(flag: Autonomia::Agents::Knowledge::Processors::Pdf::FLAG_DO_PDF) { blocos_das_linhas(linhas, folhas) } if texto.present?
    texto
  rescue OCR::Indisponivel
    raise UnsupportedFormat, 'foto_ocr_unavailable'
  rescue OCR::Falhou
    raise ExtractionError, 'foto_ocr_failed'
  end
end
