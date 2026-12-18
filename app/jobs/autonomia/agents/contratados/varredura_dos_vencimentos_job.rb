# A VARREDURA DOS VENCIMENTOS (#3991), uma vez por dia, no meio da manhã (config/schedule.yml): acha as garantias emitidas que vencem
# nos próximos `LembreteDeVencimento::ANTECEDENCIA` dias e ainda não tiveram o lembrete daquela data, as que mandaram e esperam a
# confirmação do canal e as que ficaram no meio do envio. Enfileira uma passada por garantia; quem decide e trava contra o lembrete
# repetido é o lembrete.
#
# Antes, dá a data às emitidas sem ela: a emissão feita por um processo da versão anterior durante a subida (#3991) não a gravou.
class Autonomia::Agents::Contratados::VarreduraDosVencimentosJob < ApplicationJob
  queue_as :scheduled_jobs

  Emissao = ::Autonomia::Agents::EmissaoDeGarantia
  Lembrete = ::Autonomia::Agents::Tools::Native::SeguroGarantia::LembreteDeVencimento

  def perform
    preencher_os_vencimentos
    devidas.find_each { |emissao| ::Autonomia::Agents::Contratados::LembrarVencimentoJob.perform_later(emissao.id) }
  end

  private

  # Só a data, sem as validações: uma emissão antiga torta não pode parar a varredura de todas as contas.
  def preencher_os_vencimentos
    Emissao.where(estado: Emissao::EMITIDA, vence_em: nil).where.not(cotacao_id: nil).includes(:cotacao).find_each do |emissao|
      fim = emissao.cotacao&.cotacao.to_h.dig('garantia', 'fim').presence
      emissao.update_column(:vence_em, fim) if fim # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def devidas
    hoje = Date.current
    no_prazo = Emissao.where(estado: Emissao::EMITIDA, vence_em: (hoje + 1)..(hoje + Lembrete::ANTECEDENCIA))
                      .where("lembrete ->> 'para' IS DISTINCT FROM CAST(vence_em AS text) OR lembrete ->> 'estado' IS NULL")
    em_curso = Emissao.where("lembrete ->> 'estado' IN (?)", [Emissao::LEMBRETE_ENVIADO, Emissao::LEMBRETE_MANDANDO])
                      .where("lembrete ->> 'para' = CAST(vence_em AS text)")
    no_prazo.or(em_curso).select(:id)
  end
end
