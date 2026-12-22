# De quem é o seguro, lido de novo no PDF guardado nele (#4030). Corrigir o número tira o dono (Carteira::Corrigir); quando o
# número novo é o do PDF, o PDF diz outra vez de quem é o seguro, e o cliente certo volta a ser reconhecido sem ninguém
# anexar nada. Recebe só ids. É leitura paga: só na conta que tem o agente que conhece o seguro (Carteira::Coberturas.liberada?).
class Carteira::DonoPeloPdfJob < ApplicationJob
  queue_as AgentToolsQueue::LEITURAS_AGORA.to_sym

  def self.pedir(apolice)
    return unless apolice.dono_documento.nil? && apolice.pdf.attached? && Carteira::Coberturas.liberada?(apolice.account)

    perform_later(apolice.id, apolice.pdf.blob_id)
  end

  def perform(apolice_id, arquivo_id)
    apolice = Carteira::Apolice.find_by(id: apolice_id)
    return unless apolice && Carteira::Coberturas.liberada?(apolice.account) && falta?(apolice, arquivo_id)

    resultado = Carteira::Leitor::DoSeguro.new(apolice).call
    return unless resultado.lido?

    apolice.with_lock do
      documento = Carteira::DonoDoSeguro.do_pdf(apolice, resultado.campos)
      apolice.update!(dono_documento: documento) if documento && falta?(apolice, arquivo_id)
    end
  end

  private

  # O PDF ainda é o que foi pedido, e ninguém disse de quem é o seguro enquanto ele era lido.
  def falta?(apolice, arquivo_id)
    apolice.dono_documento.nil? && apolice.pdf.attached? && apolice.pdf.blob_id == arquivo_id
  end
end
