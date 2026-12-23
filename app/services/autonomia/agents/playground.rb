module Autonomia
  module Agents
    # "Testar" — camada fina de sandbox sobre o Answerer. Recebe agent + message + history
    # opcional, SEM conversa/inbox real. Delega direto ao Answerer (síncrono). Camada explícita
    # p/ o controller e p/ futura divergência Testar vs Operar (Fase D). NUNCA expõe prompt/IP.
    class Playground
      # #1367 — o Testar é medido à parte do atendimento (que segue `agente_resposta`).
      USAGE_FEATURE = 'agente_teste'.freeze

      # Tema 6 (#1428): o Testar, a prova do ajuste e a comparação da base medem o MESMO agente
      # que atende o cliente: sem o portão de confiança, como o Responder (`trust_instruction`). Com o portão, a resposta
      # do modelo era trocada pela mensagem fixa, e o dono testava um agente que o cliente nunca vê. A Lia
      # (insurance_quote) fica no portão (decisão do Rodrigo de 30/10, D6).
      # TODO(#2382): desvio por tipo de agente, temporário; o Testar da Lia também deve medir o motor do atendimento.
      def self.como_no_atendimento?(agent)
        agent.agent_type != 'insurance_quote'
      end

      # #2918: as rodadas do Testar e do Copiloto são as do atendimento (`RodadasDoTurno`): o agente com ajudante ou com
      # pronta testa com as mesmas da produção. A Lia fica no desvio dela (o TODO acima): uma rodada, como antes.
      def self.rodadas(agent)
        como_no_atendimento?(agent) ? RodadasDoTurno.para(agent) : {}
      end

      # account_user: quem testa (#4010). Sem ele, o teste não mostra o que o agente vende.
      def initialize(agent:, message:, history: [], images: [], account_user: nil)
        @agent = agent
        @message = message
        @history = history
        @images = Array(images)
        @account_user = account_user
      end

      # -> Autonomia::Agents::AnswerResult
      # #4010: o agente que vende no Direct testa com o que ele vende lá; sem isso, "quanto custa?" daria "não sei".
      def run
        venda = Crm::MetaAds::ComentariosIa::Venda::Contexto.do_teste(@agent, account_user: @account_user)
        return Crm::MetaAds::ComentariosIa::Venda::Resposta.new(venda: venda, contexto_do_turno: venda.texto, **turno).answer if venda

        Answerer.new(**turno).answer
      end

      private

      def turno
        # Tema 14 (#1434) e #2918: as mesmas rodadas da produção (ajudante, pronta).
        { agent: @agent, query: @message, history: @history, images: @images, feature: USAGE_FEATURE,
          trust_instruction: self.class.como_no_atendimento?(@agent), **self.class.rodadas(@agent) }
      end
    end
  end
end
