# Faz o resumo e o texto de uma ligação gravada (#3508, Waha::Ligacoes::Resumo) e decide o que fazer quando a IA falha:
# a falha passageira tenta de novo pelas ESPERAS (depois, "Não deu"); sem crédito, de hora em hora por um dia; chave
# recusada para e avisa os administradores (salvar a chave refaz sozinho, Waha::Ligacoes::ResumosParadosJob).
class Waha::Ligacoes::ResumoJob < ApplicationJob
  queue_as :low

  ESPERAS = Crm::Ai::FalhaDaMidia::ESPERAS.first(5).freeze
  SEM_CREDITO_ESPERA = 1.hour
  SEM_CREDITO_TENTATIVAS = 24

  def perform(call_id, tentativa = 0)
    call = Call.waha.find_by(id: call_id)
    return if call.nil?

    @resumo = Waha::Ligacoes::Resumo.new(call)
    @resumo.perform
  rescue Waha::Ligacoes::Resumo::Parou => e
    parar(call, e.estado)
  rescue *Crm::Ai::FalhaDaMidia::FALHAS_DA_LEITURA => e
    Rails.logger.warn("[waha][resumo] call=#{call_id} tentativa=#{tentativa} erro=#{e.class}")
    falhou(call, Waha::Ligacoes::Resumo.natureza(e), tentativa)
  end

  private

  def falhou(call, natureza, tentativa)
    case natureza
    when 'passageira'
      espera = ESPERAS[tentativa]
      return parar(call, 'nao_deu') if espera.nil?

      self.class.set(wait: espera).perform_later(call.id, tentativa + 1)
    when 'sem_credito'
      parar(call, natureza)
      self.class.set(wait: SEM_CREDITO_ESPERA).perform_later(call.id, tentativa + 1) if tentativa < SEM_CREDITO_TENTATIVAS
    else
      parar(call, natureza)
    end
  end

  def parar(call, estado)
    @resumo.marcar!(estado: estado)
    Waha::Ligacoes::AvisoDaChave.new(call.account, estado).avisar if %w[chave_invalida sem_credito].include?(estado)
  end
end
