# A chave da OpenAI que a pessoa colou serve? (#4087, termo 5.9) Quem diz é o modelo que atende o cliente, com um pedido
# mínimo: a lista de modelos da OpenAI responde mesmo sem crédito, e não serve para saber.
module Onboarding::Chave::Conferencia
  CERTA = 'certa'.freeze
  ERRADA = 'errada'.freeze
  SEM_CREDITO = 'sem_credito'.freeze
  # A OpenAI está fora ou demorou: ainda não dá para saber. Recusa que não passa sozinha, como a do modelo que a conta não
  # tem, é `ERRADA`.
  SEM_RESPOSTA = 'sem_resposta'.freeze
  # Roda na requisição, que o rack-timeout corta em 15 s.
  TEMPO = 6

  module_function

  def de(credencial)
    cliente = Crm::Ai::ResponsesClient.new(credential: credencial, max_retries: 0, log_so_tipo_e_status: true)
    cliente.create(model: Autonomia::Agents::Config::ANSWERER_MODEL, instructions: 'Responda só: ok', input: 'oi',
                   reasoning_effort: 'none', timeout: TEMPO)
    CERTA
  rescue *Onboarding::Montagem::Proposta::FALHAS => e
    da_falha(e)
  end

  def da_falha(erro)
    return SEM_RESPOSTA unless erro.is_a?(Crm::Ai::ResponsesClient::Error)
    return SEM_CREDITO if erro.sem_credito?

    erro.status.nil? || erro.passageira? ? SEM_RESPOSTA : ERRADA
  end
end
