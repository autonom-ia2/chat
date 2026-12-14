# A ligação do WhatsApp para a IA do CRM e a da Automação (#3637, item 1; Part of #3475). A ligação entra na conversa
# como UMA linha de atividade (`waha_call_summary`: a recebida, Waha::RichNative::Inbound::Call; a feita,
# Waha::Ligacoes::LinhaDeSaida), e o conteúdo fica na `Call` que aponta para ela (calls.message_id): resumo, falas, quem
# atendeu e quanto durou. Os leitores descartam as atividades de propósito (são ruído de sistema); aqui a linha de cada
# ligação JÁ ENCERRADA volta a contar como um item da conversa, na ordem do tempo (o id e a hora da linha), com o texto
# da memória dos agentes (Autonomia::Agents::LinhaDoTempo.linha): quem atendeu, quanto durou, o que o cliente quis e o
# que ficou combinado; sem resumo, as últimas falas; sem nada, só a linha (estado e duração). Nunca texto vazio.
#
# - `com_linhas`: o escopo de mensagens do leitor mais as linhas das ligações encerradas das mesmas conversas, por uma
#   subconsulta em calls.message_id. Não lê `content_attributes` (JSON gravado como texto, que o `->>` não enxerga).
# - `Leitura`: a ligação e o texto de cada linha de uma lista já carregada: uma consulta para as ligações e outra para
#   os nomes dos agentes, nunca uma por linha.
# - `nova_depois?`: uma ligação com conversa, ou que o cliente fez, terminou depois de um instante (o "fato novo" das
#   travas da IA, como a mensagem nova do cliente).
# - `texto_do_cliente`: só o que veio do cliente (o resumo pronto ou as falas dele), para quem trata o texto como fala
#   do cliente (a prova da memória, o OptOutClassifier): a fala do atendente é eco nosso.
# - `por_gente?`: uma pessoa falou com o cliente (LastTurns, com a passagem para pessoa pendente).
#
# A linha da ligação da API oficial (e do Twilio) é outra (#3759): o cartão `voice_call` (Voice::CallMessageBuilder), que o
# Chatwoot grava como mensagem do cliente na recebida ("WhatsApp Call") e nossa na feita. É a mesma ligação, com a mesma
# Call apontando para ele: aqui conta como linha (`cartao?`), nunca como fala de alguém. O cartão de ligação que ainda toca
# fica de fora, como a atividade; quem lê `incoming`/`outgoing` sem passar por `com_linhas` tira os cartões com
# `sem_cartoes`. O message_type do Chatwoot não muda: muda quem lê.
#
# Conversa sem ligação: o escopo devolve as mesmas mensagens de antes, e a IA lê exatamente o que lia. A ligação que
# ainda toca, e a que não tem linha na conversa (calls.message_id vazio), ficam de fora.
#
# Custo: cada ligação ocupa um item da janela do leitor (no lugar da mensagem mais antiga), com ~150 a ~500 caracteres
# (~40 a ~130 tokens, até ~250 com as últimas falas); nada é pago aqui, tudo vem do que está guardado.
module Crm::Ai::Ligacoes
  # O papel da ligação nos leitores que dizem quem falou (Crm::Ai::ContextBuilder): nem o cliente nem a equipe sozinhos.
  PAPEL = 'call'.freeze

  module_function

  # O modelo Call (e o has_one :call da mensagem) vem do overlay enterprise.
  def ativa?
    Message.reflect_on_association(:call).present?
  end

  # tipos: nil = tudo menos atividade (o filtro de quase todo leitor); ou os message_type que o leitor lê. O escopo vem
  # sem includes, limit nem ordem (o `or` exige os dois lados iguais fora do where); quem chama acrescenta depois.
  def com_linhas(escopo, account_id, conversation_ids, tipos: nil)
    base = tipos ? escopo.where(message_type: tipos) : escopo.where.not(message_type: :activity)
    return base unless ativa?

    sem_cartoes(base).or(escopo.where(id: linhas(account_id, conversation_ids)))
  end

  # A mensagem tem a forma de uma linha de ligação: a atividade da WAHA ou o cartão da API oficial e do Twilio. Se é
  # mesmo a linha de uma ligação encerrada, quem diz é `linha?` (ou a Leitura).
  def cartao?(message) = message.activity? || message.voice_call?

  # As mensagens escritas, sem os cartões de ligação (`voice_call`): para quem lê `incoming`/`outgoing` como fala.
  def sem_cartoes(escopo) = escopo.where.not(content_type: :voice_call)

  # Os estados de ligação encerrada, para a consulta em SQL de quem lê a tabela direto (Crm::Conversations::LastTurns).
  def terminais = (ativa? ? ::Call::TERMINAL_STATUSES : [])

  def linhas(account_id, conversation_ids)
    ::Call.where(account_id: account_id, conversation_id: conversation_ids, status: ::Call::TERMINAL_STATUSES)
          .where.not(message_id: nil).select(:message_id)
  end

  # Houve conversa: o cliente atendeu a ligação feita (Waha::Ligacoes::LinhaDeSaida), ou alguém (pessoa ou agente)
  # atendeu a recebida (Autonomia::Agents::LinhaDoTempo).
  def atendida?(call)
    call.outgoing? ? Waha::Ligacoes::LinhaDeSaida.conversaram?(call) : Autonomia::Agents::LinhaDoTempo.conversou?(call)
  end

  # O cliente fez a ligação (atendida ou não), ou atendeu a nossa: fato novo, como a mensagem dele.
  def do_cliente?(call)
    call.incoming? || atendida?(call)
  end

  # Uma ligação do cliente (do_cliente?) terminou depois de `desde` (e até `ate`). O fim gravado tem precisão de segundo:
  # no mesmo segundo de `desde` (ou de `ate`), conta como dentro, porque perder a ligação é pior que reavaliar uma vez.
  # O `updated_at` só pré-filtra: o encerramento grava o fim no mesmo update!, então ele nunca é anterior ao segundo do fim.
  def nova_depois?(account_id, conversation_ids, desde, ate = nil)
    return false unless ativa?

    escopo = ::Call.where(account_id: account_id, conversation_id: conversation_ids, status: ::Call::TERMINAL_STATUSES)
                   .where('calls.updated_at >= ?', desde.change(usec: 0))
    escopo = escopo.where('calls.created_at <= ?', ate) if ate
    escopo.to_a.any? { |call| do_cliente?(call) && fim(call).to_i >= desde.to_i && (ate.nil? || fim(call).to_i <= ate.to_i) }
  end

  # Uma ligação encerrada da conversa mudou depois de `momento`: regravada (fim, falas, gravação) ou com o resumo pronto.
  # O resumo chega por Call#merge_meta!, que não toca o `updated_at`; vale a hora gravada nele (em segundos, o mesmo
  # segundo conta como depois).
  def mudou_depois?(account_id, conversation_id, momento)
    return false unless ativa?

    ::Call.where(account_id: account_id, conversation_id: conversation_id, status: ::Call::TERMINAL_STATUSES).to_a.any? do |call|
      resumo = call.meta.to_h[::Waha::Ligacoes::Resumo::CHAVE]
      call.updated_at > momento || (resumo.is_a?(Hash) && resumo['em'].to_i >= momento.to_i)
    end
  end

  # O fim que o encerramento grava (meta['ended_at'], Waha::Ligacoes::Fim), em segundos; sem ele, o começo mais a duração
  # (sem conversa, o toque). Nunca o `updated_at`, que muda quando as falas ou a gravação chegam depois.
  def fim(call)
    gravado = call.meta.to_h['ended_at']
    return Time.zone.at(gravado) if gravado.is_a?(Numeric)

    (call.started_at || call.created_at) + call.duration_seconds.to_i.seconds
  end

  # Quantas ligações encerradas da conversa tiveram conversa: cada uma é uma troca dos dois lados.
  def atendidas(account_id, conversation_id)
    return 0 unless ativa?

    ::Call.where(account_id: account_id, conversation_id: conversation_id, status: ::Call::TERMINAL_STATUSES)
          .to_a.count { |call| atendida?(call) }
  end

  # Só o que veio do cliente na ligação (LinhaDoTempo.do_cliente), ou nil: a prova da memória do CRM.
  def texto_do_cliente(message)
    leitura = Leitura.new(message.account_id)
    Autonomia::Agents::LinhaDoTempo.do_cliente(leitura.call(message)) if leitura.ligacao?(message)
  end

  # Uma pessoa falou com o cliente (a régua da LinhaDoTempo): a da equipe atendeu no painel (também a passada pela agente
  # de IA), alguém atendeu no celular da empresa, ou a equipe ligou e o cliente atendeu. A agente de IA sozinha, não.
  def por_gente?(call)
    return false unless atendida?(call)
    return true if call.end_reason == Autonomia::Agents::LinhaDoTempo::NO_CELULAR
    return call.meta.to_h[Autonomia::Agents::LinhaDoTempo::AGENTE].blank? if call.outgoing?

    call.accepted_by_agent_id.present?
  end

  # A mensagem é a linha de uma ligação encerrada. Só a atividade e o cartão de ligação consultam a ligação.
  def linha?(message)
    cartao?(message) && ativa? && ::Call::TERMINAL_STATUSES.include?(message.call&.status)
  end

  # As ligações das linhas de uma lista de mensagens, lidas de uma vez (`carregar`) e guardadas por id da mensagem.
  class Leitura
    def initialize(account_id)
      @account_id = account_id
      @calls = {}
      @agentes = {}
    end

    # Lê numa consulta as ligações das atividades da lista que ainda não leu (e os nomes dos agentes, noutra).
    def carregar(messages)
      faltam = nao_lidas(messages)
      return self if faltam.empty? || !Crm::Ai::Ligacoes.ativa?

      faltam.each { |id| @calls[id] = nil }
      calls = ::Call.where(account_id: @account_id, message_id: faltam, status: ::Call::TERMINAL_STATUSES).includes(:accepted_by_agent).to_a
      @agentes.merge!(Autonomia::Agents::LinhaDoTempo.nomes_dos_agentes(calls, @account_id, nil))
      calls.each { |call| @calls[call.message_id] = call }
      self
    end

    def nao_lidas(messages)
      messages.select { |message| Crm::Ai::Ligacoes.cartao?(message) && !@calls.key?(message.id) }.map(&:id)
    end

    def call(message)
      return unless Crm::Ai::Ligacoes.cartao?(message)

      carregar([message]) unless @calls.key?(message.id)
      @calls[message.id]
    end

    def ligacao?(message) = call(message).present?

    def texto(message) = Autonomia::Agents::LinhaDoTempo.linha(call(message), @agentes)

    def atendida?(message) = Crm::Ai::Ligacoes.atendida?(call(message))

    def fim(message) = Crm::Ai::Ligacoes.fim(call(message))
  end
end
