# Pede à Meta os três modelos do lembrete da renovação (#4143), assim que a conta liga, troca de WhatsApp ou autoriza o
# custo: a análise da Meta leva de minutos a um dia, e o primeiro lembrete não espera por ela. Só no WhatsApp oficial e com o
# custo autorizado. Repetir é seguro: o Garantir não duplica pelo nome. Com a Meta fora do ar, tenta de novo; o que ainda
# assim faltar é pedido de novo uma vez por dia (AvisosDaContaJob). O pedido de autorização já atendido sai do sino.
class Carteira::Renovacao::ModelosDoAvisoJob < ApplicationJob
  class MetaFora < StandardError; end

  Aviso = Carteira::Renovacao::AvisoAoCliente
  META_FORA = 'meta_fora'.freeze

  queue_as :low
  retry_on MetaFora, wait: 5.minutes, attempts: 3 do |job, erro|
    ChatwootExceptionTracker.new(erro, account: Account.find_by(id: job.arguments.first)).capture_exception
  end

  def perform(account_id)
    config = Carteira::RenovacaoConfig.find_by(account_id: account_id)
    return if config.nil?

    Aviso::PedirAutorizacao.recolher(config)
    caixa = Aviso.caixa(config) if Aviso.ligado?(config)
    return unless caixa && Aviso::Modelos.pode_pedir?(caixa)

    Aviso::MARCOS.each_key { |momento| pedir(caixa, momento) }
  end

  private

  def pedir(caixa, momento)
    modelo = Aviso::Modelos.garantir(caixa, momento, criar: true)
    Rails.logger.info("[carteira][renovacao] modelo do lembrete inbox=#{caixa.id} momento=#{momento} " \
                      "status=#{modelo[:status]} motivo=#{modelo[:motivo] || '-'}")
    raise MetaFora, "account_id=#{caixa.account_id} inbox_id=#{caixa.id}" if modelo[:motivo] == META_FORA
  end
end
