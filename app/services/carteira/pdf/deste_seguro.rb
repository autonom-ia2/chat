# "É deste seguro" (#4148): a leitura não garantiu que o PDF é só deste seguro (Carteira::Coberturas::PDF_NAO_CONFIRMADO), e quem o viu
# disse que é. A partir daí o agente pode mandá-lo ao cliente. Fica na história quem confirmou.
#
# Vale para o arquivo que a pessoa viu (`arquivo`, o id dele), e só enquanto ele é o do seguro. O mesmo arquivo guardado no seguro de outra
# pessoa continua sem sair (Carteira::Coberturas::PDF_DE_OUTRA_PESSOA).
module Carteira::Pdf::DesteSeguro
  CONFIRMADO = 'pdf_confirmado'.freeze

  module_function

  # Com o seguro travado e relido: uma leitura que termine na mesma hora não se perde.
  def confirmar(apolice, user:, arquivo:)
    apolice.with_lock do
      next unless apolice.pdf.attached? && apolice.pdf.blob_id == arquivo &&
                  Carteira::Coberturas.motivo_do_pdf(apolice) == Carteira::Coberturas::PDF_NAO_CONFIRMADO

      Carteira::Coberturas.gravar(apolice, coberturas: apolice.coberturas.merge('so_dele' => true))
      apolice.eventos.create!(tipo: CONFIRMADO, quando: Time.current, user: user)
    end
  end
end
