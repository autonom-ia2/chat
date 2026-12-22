# As coberturas e as franquias de um seguro, lidas do PDF que está guardado nele (#4030). É o que deixa o agente responder
# "cobre vidro?" pelo que está escrito na apólice. A leitura é paga: acontece uma vez por PDF, fora da conversa
# (Carteira::LerCoberturasJob), só na conta com a flag do agente e a leitura de PDF liberada.
#
# - Carteira::Coberturas::Perguntar: a pergunta ao modelo e a conferência do que ele devolveu;
# - Carteira::Coberturas::Ler: lê o PDF do seguro e guarda.
#
# Quem pede: a rotina (Carteira::CoberturasPendentesJob), antes de o cliente perguntar, e a consulta do agente
# (Carteira::SegurosParaOAgente), para o PDF que chegou agora.
module Carteira::Coberturas
  # A leitura que não terminou neste prazo se perdeu (ou a IA estava fora do ar) e pode ser pedida de novo.
  PERDIDA = 24.hours

  module_function

  def liberada?(account)
    Autonomia::Agents::Tools::Native::SegurosDoCliente.ligada?(account) && Carteira::Leitor::Liberado.para?(account)
  end

  # -> a lista guardada, só se for do PDF que está no seguro agora; senão nil.
  def de(apolice)
    apolice.coberturas if apolice.pdf.attached? && apolice.coberturas_do_pdf == apolice.pdf.blob_id
  end

  # Põe a leitura na fila, uma vez por PDF. -> true quando pôs.
  def pedir(apolice)
    return false unless liberada?(apolice.account) && apolice.pdf.attached?

    pediu = apolice.with_lock { marcar(apolice) }
    Carteira::LerCoberturasJob.perform_later(apolice.id) if pediu
    pediu
  end

  # `update_columns`: não é mudança do seguro, e não pode esbarrar na validação de um campo antigo.
  def marcar(apolice)
    arquivo = apolice.pdf.blob_id
    return false if arquivo.nil? || (apolice.coberturas_do_pdf == arquivo && (apolice.coberturas || apolice.coberturas_pedidas_em > PERDIDA.ago))

    apolice.update_columns(coberturas: nil, coberturas_do_pdf: arquivo, coberturas_pedidas_em: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end
  private_class_method :marcar
end
