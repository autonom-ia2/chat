module Autonomia
  module Agents
    # "Copiloto" — sugestão de rascunho ao ATENDENTE humano (não ao cliente final). Reusa o
    # Answerer. Diferença semântica do Testar: SEMPRE devolve um `reply` mesmo sob handoff (o
    # humano revisa). Quando o portão de confiança suprime o `reply` (handoff com fallback nil),
    # cai no `raw_reply` — o melhor esforço do modelo antes do portão (conteúdo gerado, não é IP).
    # NUNCA expõe instruction/scaffold/prompt; o jbuilder /suggest filtra a fronteira de segurança.
    class Copilot
      # A última ferramenta, que o relógio das rodadas não vê: a fonte mais lenta leva até 122 s (`FerramentasProntas`).
      ULTIMA_FERRAMENTA = 130

      # Quantos segundos a resposta pode levar (#4189), dos prazos do `Crm::Ai::ResponsesClient`: o relógio das rodadas do
      # agente, mais a rodada que começou no fim dele, a ferramenta que ela chamou e a ida final, cada ida com as novas
      # tentativas dela. No agente comum, 23 min; com ferramenta pronta, quase 30; com ajudante, mais do que o pedido
      # vale (30). Passou disso, o processo que respondia caiu; antes, ele pode estar trabalhando, e um segundo repetiria
      # as ferramentas do primeiro.
      def self.tempo_maximo(agent)
        cliente = Crm::Ai::ResponsesClient
        rodadas = agent ? Playground.rodadas(agent) : {}
        ida = ((cliente::MAX_RETRIES + 1) * cliente::REQUEST_TIMEOUT) + (1..cliente::MAX_RETRIES).sum
        (rodadas[:max_segundos] || cliente::MAX_SEGUNDOS_DE_FERRAMENTA) + (2 * ida) + ULTIMA_FERRAMENTA
      end

      # documents: [{ name:, text: }] dos arquivos que a equipe anexou ao copiloto (#3198), lidos dentro da cerca de
      # documento do PromptBuilder: dado para ler, nunca ordem.
      def initialize(agent:, message:, history: [], retrieval_query: nil, documents: [])
        @agent = agent
        @message = message
        @history = history
        @retrieval_query = retrieval_query
        @documents = documents
      end

      # -> Autonomia::Agents::AnswerResult (com reply garantido p/ o atendente revisar)
      # `so_consulta` (#4165): pedir uma sugestão não grava em outro sistema nem gera cobrança de consulta. Na conversa com
      # o copiloto (`ConversationChat`), quem pede é a pessoa, por escrito: ele segue com todas as ferramentas.
      def suggest(so_consulta: true)
        # AUDIÊNCIA = :customer. O rascunho do copiloto é texto CLIENTE-FACING: ele é inserido direto no
        # composer de resposta ao cliente (ConversationCopilot#draft_reply, widget reply_suggestion). Por
        # isso NÃO usamos :attendant aqui (geraria meta-texto "sugestão ao atendente" no campo do cliente).
        # A regra anti-"material" universal do v2 já vale p/ :customer, então o copiloto interno também
        # não cita "material" (decisão do PO). :attendant fica reservado p/ um copiloto analítico futuro.
        # Tema 14 (#1434) e #2918: as mesmas rodadas da produção (ajudante, pronta), pela régua do Testar.
        Answerer.new(agent: @agent, query: @message, history: @history, audience: :customer, documents: @documents,
                     so_consulta: so_consulta, retrieval_query: @retrieval_query, **Playground.rodadas(@agent)).answer
      end
    end
  end
end
