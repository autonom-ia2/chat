# A VARREDURA DOS VENCIMENTOS (#3991), uma vez por dia, no meio da manhã (config/schedule.yml): acha as garantias emitidas que vencem
# nos próximos `LembreteDeVencimento::ANTECEDENCIA` dias e ainda não tiveram o lembrete daquela data, e as que mandaram e esperam a
# confirmação do canal. Enfileira uma passada por garantia; quem decide e trava contra o lembrete repetido é o lembrete.
class Autonomia::Agents::Contratados::VarreduraDosVencimentosJob < ApplicationJob
  queue_as :scheduled_jobs

  Emissao = ::Autonomia::Agents::EmissaoDeGarantia
  Lembrete = ::Autonomia::Agents::Tools::Native::SeguroGarantia::LembreteDeVencimento

  def perform
    devidas.find_each { |emissao| ::Autonomia::Agents::Contratados::LembrarVencimentoJob.perform_later(emissao.id) }
  end

  private

  def devidas
    hoje = Date.current
    no_prazo = Emissao.where(estado: Emissao::EMITIDA, vence_em: (hoje + 1)..(hoje + Lembrete::ANTECEDENCIA))
                      .where("lembrete ->> 'para' IS DISTINCT FROM CAST(vence_em AS text) OR lembrete ->> 'estado' IS NULL")
    no_prazo.or(Emissao.where("lembrete ->> 'estado' = ?", Emissao::LEMBRETE_ENVIADO)).select(:id)
  end
end
