# Lê as coberturas antes de o cliente perguntar (#4030; config/schedule.yml): na conta com um agente que responde sobre o seguro,
# põe na fila o PDF que ainda não foi lido. Só o seguro que o agente pode mostrar: com dono, sem cancelamento e que ainda
# não terminou. Uma leitura por PDF (Carteira::Coberturas.pedir).
#
# O seguro que já tinha as coberturas quando o pagamento passou a ser lido (#4146) paga uma leitura só do pagamento, aos poucos: só
# quando a conta não tem PDF novo esperando, e poucos por rodada. Quem não pode esperar é o cliente, e a pergunta dele passa na
# frente.
class Carteira::CoberturasPendentesJob < ApplicationJob
  queue_as :scheduled_jobs

  LEITURA = Carteira::Coberturas
  POR_RODADA = 20
  SO_O_PAGAMENTO_POR_RODADA = 5
  PODE_PEDIR = '(carteira_apolices.coberturas_pedidas_em IS NULL OR carteira_apolices.coberturas_pedidas_em < :de_vez ' \
               'OR (carteira_apolices.coberturas_falhas < :insiste AND carteira_apolices.coberturas_pedidas_em < :perdida))'.freeze
  SEM_LEITURA = 'carteira_apolices.coberturas_do_pdf IS DISTINCT FROM active_storage_attachments.blob_id ' \
                "OR ((carteira_apolices.coberturas -> 'linhas') IS NULL AND #{PODE_PEDIR})".freeze
  # Com `linhas` vazia, o PDF não serviu para as coberturas: o pagamento só é tentado se o cliente perguntar.
  SEM_O_PAGAMENTO = 'carteira_apolices.coberturas_do_pdf = active_storage_attachments.blob_id ' \
                    "AND jsonb_array_length(carteira_apolices.coberturas -> 'linhas') > 0 " \
                    "AND (carteira_apolices.coberturas -> 'pagamento') IS NULL AND #{PODE_PEDIR}".freeze

  # Com leitura da rodada anterior ainda na fila, não põe mais: o seguro que ela já marcou espera a vez dele, e o que não foi
  # marcado passa na frente quando o cliente pergunta (Carteira::Coberturas.pedir com `agora`).
  def perform
    return if Sidekiq::Queue.new(AgentToolsQueue::LEITURAS).size.positive?

    Account.feature_agente_conhece_seguro.find_each do |account|
      a_pedir(account).each { |apolice| LEITURA.pedir(apolice) } if LEITURA.liberada?(account)
    end
  end

  private

  def a_pedir(account)
    pendentes(account, SEM_LEITURA, POR_RODADA).to_a.presence || pendentes(account, SEM_O_PAGAMENTO, SO_O_PAGAMENTO_POR_RODADA)
  end

  def pendentes(account, falta, quantas)
    Carteira::Apolice.where(account_id: account.id, cancelado_em: nil, fim_vigencia: Carteira::Selo.hoje(account)..)
                     .where.not(dono_documento: nil).joins(:pdf_attachment)
                     .where(falta, de_vez: LEITURA::PERDIDA_DE_VEZ.ago, insiste: LEITURA::INSISTE, perdida: LEITURA::PERDIDA.ago)
                     .order(:id).limit(quantas)
  end
end
