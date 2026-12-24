# Lê as coberturas antes de o cliente perguntar (#4030; config/schedule.yml): na conta com um agente que responde sobre o seguro,
# põe na fila o PDF que ainda não foi lido. Só o seguro que o agente pode mostrar: com dono, sem cancelamento e que ainda
# não terminou. Uma leitura por PDF (Carteira::Coberturas.pedir).
#
# O seguro que já tinha as coberturas quando o pagamento passou a ser lido (#4146) não é relido aqui: a leitura é paga, e só
# acontece quando o cliente pergunta ou quando a corretora abre o seguro.
class Carteira::CoberturasPendentesJob < ApplicationJob
  queue_as :scheduled_jobs

  LEITURA = Carteira::Coberturas
  POR_RODADA = 20
  SEM_LEITURA = 'carteira_apolices.coberturas_do_pdf IS DISTINCT FROM active_storage_attachments.blob_id ' \
                "OR ((carteira_apolices.coberturas -> 'linhas') IS NULL AND (carteira_apolices.coberturas_pedidas_em IS NULL " \
                'OR carteira_apolices.coberturas_pedidas_em < :de_vez ' \
                'OR (carteira_apolices.coberturas_falhas < :insiste AND carteira_apolices.coberturas_pedidas_em < :perdida)))'.freeze

  # Com leitura da rodada anterior ainda na fila, não põe mais: o seguro que ela já marcou espera a vez dele, e o que não foi
  # marcado passa na frente quando o cliente pergunta (Carteira::Coberturas.pedir com `agora`).
  def perform
    return if Sidekiq::Queue.new(AgentToolsQueue::LEITURAS).size.positive?

    Account.feature_agente_conhece_seguro.find_each do |account|
      pendentes(account).each { |apolice| Carteira::Coberturas.pedir(apolice) } if Carteira::Coberturas.liberada?(account)
    end
  end

  private

  def pendentes(account)
    Carteira::Apolice.where(account_id: account.id, cancelado_em: nil, fim_vigencia: Carteira::Selo.hoje(account)..)
                     .where.not(dono_documento: nil).joins(:pdf_attachment)
                     .where(SEM_LEITURA, de_vez: LEITURA::PERDIDA_DE_VEZ.ago, insiste: LEITURA::INSISTE, perdida: LEITURA::PERDIDA.ago)
                     .order(:id).limit(POR_RODADA)
  end
end
