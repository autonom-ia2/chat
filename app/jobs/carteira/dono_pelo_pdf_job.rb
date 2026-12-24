# De quem é o seguro, lido de novo no PDF guardado nele (#4030). Corrigir o número tira o dono (Carteira::Corrigir); quando o
# número novo é o do PDF, o PDF diz outra vez de quem é o seguro, e o cliente certo volta a ser reconhecido sem ninguém
# anexar nada. Recebe só ids. É leitura paga: só na conta que tem o agente que conhece o seguro (Carteira::Coberturas.liberada?).
class Carteira::DonoPeloPdfJob < ApplicationJob
  queue_as AgentToolsQueue::LEITURAS_AGORA.to_sym
  # A IA fora do ar ou o arquivo ainda subindo: ninguém mais pede esta leitura, então ela tenta de novo por umas horas.
  DE_PASSAGEM = %i[modelo_falhou ia_fora_do_ar sem_arquivo].freeze
  retry_on(Carteira::Leitor::Campos::Falhou, wait: 1.hour, attempts: 4) do |job, _erro|
    Rails.logger.warn("[carteira][dono_pelo_pdf] apolice=#{job.arguments.first} desistiu")
  end

  def self.pedir(apolice)
    perform_later(apolice.id, apolice.pdf.blob_id) if falta?(apolice)
  end

  # A conta tem o agente, o seguro tem PDF (o que foi pedido, `arquivo_id`) e ninguém disse ainda de quem ele é. O PDF que espera a
  # corretora conferir (#4066) ainda não diz, nem com o seguro cancelado: gravar o dono apagaria o aviso (Carteira::ComCoberturas).
  def self.falta?(apolice, arquivo_id = apolice.pdf.blob_id)
    apolice.dono_documento.nil? && apolice.pdf.attached? && apolice.pdf.blob_id == arquivo_id &&
      Carteira::Coberturas.de(apolice).to_h['diferente'].nil? && Carteira::Coberturas.liberada?(apolice.account)
  end

  delegate :falta?, to: :class

  def perform(apolice_id, arquivo_id)
    apolice = Carteira::Apolice.find_by(id: apolice_id)
    return unless apolice && falta?(apolice, arquivo_id)

    resultado = Carteira::Leitor::DoSeguro.new(apolice).call
    raise Carteira::Leitor::Campos::Falhou, resultado.motivo.to_s if DE_PASSAGEM.include?(resultado.motivo)
    return unless resultado.lido?

    apolice.with_lock do
      documento = Carteira::DonoDoSeguro.do_pdf(apolice, resultado.campos)
      next unless documento && falta?(apolice, arquivo_id)

      apolice.update!(dono_documento: documento)
      Carteira::Pdf::Desfazer.dono_lido_no_pdf(apolice)
    end
  end
end
