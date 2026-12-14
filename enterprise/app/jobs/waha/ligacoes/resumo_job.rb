# Faz o resumo e o texto de uma ligação gravada (#3508, Waha::Ligacoes::Resumo) e decide o que fazer quando a IA falha:
# a falha passageira tenta de novo pelas ESPERAS (depois, "Não deu"); sem crédito, de hora em hora por um dia; chave
# recusada para e avisa os administradores (salvar a chave refaz sozinho, Waha::Ligacoes::ResumosParadosJob). A resposta
# que não dá para ler e o arquivo que sumiu param em "Não deu", com "Tentar de novo", sem o Sidekiq repetir.
#
# Um resumo por ligação, nunca dois (a conta pagaria duas vezes): a TRAVA segura a ligação enquanto o job roda, o que já
# está pronto não se refaz, e cada nova tentativa agendada leva a sua `cadeia`, gravada no estado do resumo. Quando a
# pessoa pede de novo ou a chave é salva, o estado muda e a tentativa agendada antes sai sem fazer nada.
class Waha::Ligacoes::ResumoJob < ApplicationJob
  queue_as :low

  ESPERAS = Crm::Ai::FalhaDaMidia::ESPERAS.first(5).freeze
  SEM_CREDITO_ESPERA = 1.hour
  SEM_CREDITO_TENTATIVAS = 24

  # `passageiras` e `sem_credito` contam as tentativas de cada espera em separado.
  def perform(call_id, passageiras = 0, sem_credito = 0, cadeia = nil)
    @call = Call.da_agente_de_voz.find_by(id: call_id)
    return if @call.nil?

    @passageiras = passageiras
    @sem_credito = sem_credito
    travar { resumir if vale?(cadeia) }
    # #3637: a ligação que o cliente fez, com o resumo pronto, passa pelo opt-out da primeira resposta à campanha. Fora
    # do `resumir`: uma falha aqui não pode virar "tentar o resumo de novo" e apagar o resumo pronto.
    CampaignJourney::OptOutReply.ligacao_resumida(@call) if @pronto
  end

  private

  # Lido já com a trava (#3565): o job que pegou a vez logo depois de outro terminar não refaz o resumo pronto, e a
  # tentativa agendada que um pedido novo trocou sai sem fazer nada. Antes da trava, a conta podia pagar duas vezes.
  def vale?(cadeia)
    @call.reload
    return false if Waha::Ligacoes::Resumo.estado(@call) == 'pronto'

    cadeia.blank? || @call.meta.to_h.dig(Waha::Ligacoes::Resumo::CHAVE, 'cadeia') == cadeia
  end

  def resumir
    @resumo = Waha::Ligacoes::Resumo.new(@call)
    @resumo.perform
    @pronto = Waha::Ligacoes::Resumo.estado(@call.reload) == 'pronto'
    avisar_a_dona
  rescue Waha::Ligacoes::Resumo::Parou => e
    parar(e.estado)
  rescue *Waha::Ligacoes::Resumo::NAO_DEU => e
    Rails.logger.warn("[waha][resumo] call=#{@call.id} erro=#{e.class}")
    parar('nao_deu')
  rescue *Crm::Ai::FalhaDaMidia::FALHAS_DA_LEITURA => e
    Rails.logger.warn("[waha][resumo] call=#{@call.id} passageiras=#{@passageiras} sem_credito=#{@sem_credito} erro=#{e.class}")
    falhou(Waha::Ligacoes::Resumo.natureza(e))
  end

  def falhou(natureza)
    case natureza
    when 'passageira'
      espera = ESPERAS[@passageiras]
      return parar('nao_deu') if espera.nil?

      agendar(espera, 'fazendo', @passageiras + 1, @sem_credito)
    when 'sem_credito'
      # Um dia tentando de hora em hora (o que o aviso promete): depois, "Não deu", com "Tentar de novo" na gravação e a
      # conversa inteira na ligação da agente de IA, em vez de um "sem crédito" que ninguém mais tenta (#3606).
      return parar('nao_deu') if @sem_credito >= SEM_CREDITO_TENTATIVAS

      agendar(SEM_CREDITO_ESPERA, natureza, @passageiras, @sem_credito + 1)
      avisar(natureza)
    else
      parar(natureza)
    end
  end

  def agendar(espera, estado, passageiras, sem_credito)
    cadeia = SecureRandom.hex(6)
    @resumo.marcar!(estado: estado, cadeia: cadeia)
    self.class.set(wait: espera).perform_later(@call.id, passageiras, sem_credito, cadeia)
  end

  def parar(estado)
    @resumo.marcar!(estado: estado)
    avisar(estado)
    avisar_a_dona
  end

  # #3606 C6: a ligação que a agente atendeu para o cliente de uma pessoa da equipe deixa a nota para ela, com o resumo
  # ou sem ele. A nota que falha não derruba o resumo: a garantia (NotaParaADonaJob) ainda escreve.
  def avisar_a_dona
    Waha::Ligacoes::NotaParaADona.escrever(@call)
  rescue StandardError => e
    Rails.logger.error("[waha][resumo] nota para a dona call=#{@call.id} erro=#{e.class}")
    ChatwootExceptionTracker.new(e, account: @call.account).capture_exception
  end

  def avisar(estado)
    Waha::Ligacoes::AvisoDaChave.new(@call.account, estado).avisar if %w[chave_invalida sem_credito].include?(estado)
  end

  def travar
    chave = "waha:ligacao:resumo:#{@call.id}"
    return unless ::Redis::Alfred.set(chave, 1, nx: true, ex: Waha::Ligacoes::Resumo::TRAVA_TTL)

    begin
      yield
    ensure
      ::Redis::Alfred.delete(chave)
    end
  end
end
