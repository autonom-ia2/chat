# A pergunta da busca reescrita (`RetrievalQuery`) enquanto o resto do preparo anda (#4082, V2).
#
# É uma ida a um modelo pequeno, de até 3 s, que antes ficava em fila com o diagnóstico, a tela e os anexos. Agora começa
# junto com eles, e a resposta espera por ela só até ESPERA, contado do começo. Não chegou: a busca segue com a mensagem como
# a pessoa escreveu, o mesmo caminho de quando a reescrita falha.
#
# A thread leva o `Registro` do turno, para o consumo entrar nele. O banco só é usado depois da resposta do modelo, para
# gravar o consumo, e a conexão volta no fim (`executor`): o pool do worker não tem folga para mais threads
# (`AgentToolsQueue`), e esperar por ele antes da chamada perderia a reescrita.
class Autonomia::Guide::ReescritaAdiantada
  ESPERA = 1.5

  def initialize(agent:, mensagem:, historico:, registro: nil)
    @mensagem = mensagem
    @inicio = agora
    @futuro = comecar(agent, historico, registro) if historico.any?
  end

  # -> as perguntas da busca: a mensagem e, quando chegou a tempo, ela reescrita.
  def perguntas
    return [@mensagem] if @futuro.nil?

    # Sem isto, um autoload na thread com esta esperando é deadlock no dev e no teste (`PrecosEmParalelo`).
    ActiveSupport::Dependencies.interlock.permit_concurrent_loads { @futuro.wait([ESPERA - (agora - @inicio), 0].max) }
    return @futuro.value if @futuro.fulfilled?

    Rails.logger.warn("[autonomia][guide][reescrita] mensagem_crua motivo=#{@futuro.rejected? ? @futuro.reason.class : 'espera'}")
    [@mensagem]
  end

  private

  def comecar(agent, historico, registro)
    # Lidas aqui, e não na thread: a conta (que o agente carrega uma vez) e a chave.
    credencial = chave_de(agent)
    Concurrent::Promises.future do
      Rails.application.executor.wrap do
        busca = ::Autonomia::Agents::RetrievalQuery.new(agent: agent, query: @mensagem, history: historico, credencial: credencial)
        registro ? registro.acompanhar { busca.call } : busca.call
      end
    end
  end

  # Falhou a leitura da chave: a thread tenta de novo, e se falhar também a busca segue com a mensagem.
  def chave_de(agent)
    ::Crm::Ai::CredentialResolver.new(account: agent.account).resolve
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.warn("[autonomia][guide][reescrita] chave #{e.class}")
    nil
  end

  def agora = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
