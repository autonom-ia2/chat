# #3540 — o anexo de mentira dos processors. Como o do ActiveStorage, entrega o download com bloco em pedaços (é assim que
# Base#with_tempfile grava o arquivo no disco) e, sem bloco, os bytes inteiros (Base#download_bytes). O double com
# `download: bytes` ignoraria o bloco e deixaria o arquivo vazio.
module AnexoDeTeste
  def anexo_de_teste(bytes)
    double('attachment', attached?: true).tap { |anexo| entregar_no_anexo(anexo, bytes) } # rubocop:disable RSpec/VerifiedDoubles
  end

  def entregar_no_anexo(anexo, bytes)
    allow(anexo).to receive(:download) { |&bloco| bloco ? bloco.call(bytes) : bytes }
  end
end

RSpec.configure { |config| config.include AnexoDeTeste }
