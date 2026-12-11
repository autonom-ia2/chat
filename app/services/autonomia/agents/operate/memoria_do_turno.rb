# Os blocos de memória do turno (#1601/#1755), só para o agente PRINCIPAL criado na página de Agentes (o Responder:
# Clara, Hubber...). Decisões do Rodrigo (17/10/2026): os especialistas e ajudantes não leem a memória (recebem o que o
# principal manda a eles), e a Lia (Agente de Cotação, `insurance_quote`) fica de fora: é um agente construído à parte,
# e a estrutura dela não muda. Só com a Fase 2. A flag `memoria_ia` e a caixa fora da memória são do CRM: o `Crm::Memoria::Leitor` chama
# `Crm::Memoria.ativa?` por dentro e devolve a leitura vazia; com ela, o pedido ao modelo sai byte a byte como antes.
#
# Se a LEITURA falhar (o Leitor é código do CRM: banco, dado inesperado), o turno segue sem memória e o erro vai ao
# rastreador com a conta: a IA nunca fica muda nem a cotação some por causa da memória. A montagem do nosso lado
# (PromptParts::Memoria) não tem rescue: erro nela aparece nos specs.
#
# #3713: a última ligação com conversa do contato em OUTRA conversa, dos últimos JANELA_DA_LIGACAO, entra no bloco "antes
# desta conversa", com o que ficou combinado nela, para quem volta numa conversa nova. É uma linha montada na leitura,
# de origem própria ("resumo de ligação": traz fala do cliente e o resumo da IA, não é texto só do código): não vira
# fato gravado nem "cliente informou" (#3637: o combinado pode trazer a oferta do atendente e nunca prova fato).
# Passados VIGENTE_DA_LIGACAO, ela vai como "antigo": o agente confirma antes de usar. A mesma memória vai à voz (`da_voz`), na instrução da ligação.
module Autonomia::Agents::Operate::MemoriaDoTurno
  ULTIMA_LIGACAO = 'ultima_ligacao'.freeze
  ROTULO_DA_LIGACAO = 'Última ligação, em outra conversa'.freeze
  JANELA_DA_LIGACAO = 30.days
  VIGENTE_DA_LIGACAO = 7.days
  # Quantas ligações encerradas olhar para achar a última com conversa.
  LIGACOES_OLHADAS = 20
  MAX_DA_LIGACAO = 900

  module_function

  # -> PromptParts::Memoria::Blocos
  def blocos(conversation:, agent:, finalidade: :responder)
    vazio = ::Autonomia::Agents::PromptParts::Memoria::Blocos.vazio
    return vazio if conversation.nil? || agent&.agent_type == 'insurance_quote'
    return vazio unless ::Autonomia::Agents::Fase2.ligada?(conversation.account)

    leitura = ler(conversation, agent, finalidade)
    return vazio if leitura.nil?

    ::Autonomia::Agents::PromptParts::Memoria.montar(com_a_ultima_ligacao(leitura, conversation, agent), conversation: conversation)
  end

  # Os mesmos blocos, num texto só, para a instrução da ligação de voz (Voz::Instrucao.partes, no contexto: no corte do
  # Voz::CabeNoLive saem com ele e ficam com o backend). nil sem memória.
  def da_voz(conversation:, agent:)
    memoria = blocos(conversation: conversation, agent: agent)
    [memoria.antes, memoria.fatos, memoria.sistema].compact.join("\n\n").presence
  end

  # Só com a memória ligada (a leitura vazia é a flag desligada ou a caixa fora da memória).
  def com_a_ultima_ligacao(leitura, conversation, agent)
    return leitura if leitura.vazio?

    call = ultima_ligacao_de_outra_conversa(conversation)
    call ? leitura.with(antes: [*leitura.antes, linha_da_ligacao(call, conversation, agent)]) : leitura
  end

  # `account_id` junto: o índice das ligações por contato começa pela conta.
  def ultima_ligacao_de_outra_conversa(conversation)
    return unless conversation.respond_to?(:calls) && conversation.contact_id

    ::Call.where(account_id: conversation.account_id, contact_id: conversation.contact_id, status: ::Call::TERMINAL_STATUSES)
          .where.not(conversation_id: conversation.id).where(created_at: JANELA_DA_LIGACAO.ago..)
          .includes(:accepted_by_agent).reorder(created_at: :desc, id: :desc).limit(LIGACOES_OLHADAS)
          .find { |call| ::Autonomia::Agents::LinhaDoTempo.conversou?(call) }
  end

  def linha_da_ligacao(call, conversation, agent)
    linha_do_tempo = ::Autonomia::Agents::LinhaDoTempo
    texto = linha_do_tempo.linha(call, linha_do_tempo.nomes_dos_agentes([call], conversation.account_id, agent))
    ::Crm::Memoria::Leitor::Linha.new(id: nil, chave: ULTIMA_LIGACAO, rotulo: ROTULO_DA_LIGACAO, valor: texto.truncate(MAX_DA_LIGACAO),
                                      origem: :ligacao, em: call.created_at, message_id: nil, card_id: nil,
                                      status: call.created_at > VIGENTE_DA_LIGACAO.ago ? :vigente : :vencido)
  end

  def ler(conversation, agent, finalidade)
    ::Crm::Memoria::Leitor.para(finalidade: finalidade, account: conversation.account, conversation: conversation, agent: agent)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: conversation.account).capture_exception
    nil
  end
end
