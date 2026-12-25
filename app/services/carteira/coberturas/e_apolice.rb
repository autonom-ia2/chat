# "É a apólice" (#4222): a IA disse que o PDF não é uma, e a pessoa disse que é. Fica em `coberturas['e_apolice']` do seguro, e a leitura das
# coberturas não pergunta isso de novo (Carteira::Coberturas::Ler). A marca é do arquivo: corrigido o cadastro, ela fica; trocado o PDF, sai.
#
# Ela só responde se o papel é uma apólice. De quem ele é, continua sendo conferido.
module Carteira::Coberturas::EApolice
  CHAVE = 'e_apolice'.freeze

  module_function

  def dita?(apolice) = apolice.coberturas.to_h.key?(CHAVE)

  # As colunas do PDF que falta ler, com a marca. marca: o que o "Desfazer" devolve (Carteira::Pdf::Conferencia).
  def colunas(arquivo, marca = {})
    { coberturas: { CHAVE => marca }, coberturas_do_pdf: arquivo, coberturas_pedidas_em: nil, coberturas_falhas: 0 }
  end

  def marcar(apolice, marca = {})
    Carteira::Coberturas.gravar(apolice, **colunas(apolice.pdf.blob_id, marca))
  end
end
