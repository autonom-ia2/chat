# O Guia se passa por cliente e o agente responde, na frente da pessoa, antes de falar com cliente de verdade (#4087,
# termo 5.6). É o motor do atendimento no modo de prova (`Answerer`, `prova: true`): sem ferramenta, sem conversa criada
# e sem nada enviado.
class Onboarding::Montagem::Ensaio
  FEATURE = 'primeiros_passos_ensaio'.freeze

  def initialize(agente:, perguntas:)
    @agente = agente
    @perguntas = perguntas
  end

  # -> [{ 'pergunta' =>, 'resposta' => }], só até onde o agente respondeu. Vazio: a tela segue sem o ensaio.
  def perform
    falas = []
    @perguntas.each do |pergunta|
      resposta = responder(pergunta, falas)
      break if resposta.nil?

      falas << { 'pergunta' => pergunta, 'resposta' => resposta }
    end
    falas
  end

  private

  def responder(pergunta, falas)
    historico = falas.flat_map { |fala| [{ role: 'user', content: fala['pergunta'] }, { role: 'assistant', content: fala['resposta'] }] }
    Autonomia::Agents::Answerer.new(agent: @agente, query: pergunta, history: historico, feature: FEATURE, prova: true,
                                    allow_web_search: false, trust_instruction: true).answer.reply.presence
  end
end
