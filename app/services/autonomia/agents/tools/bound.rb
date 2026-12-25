# Uma ferramenta LIGADA a um agente, pronta para o turno (#312).
#
# Existem duas origens — a HTTP cadastrada pelo dono da conta (`Autonomia::Agents::Tool`) e a
# nativa declarada em código (`Tools::Native::Base`). Quem executa o turno não deveria precisar
# saber qual é qual: aqui as duas viram o mesmo contrato — `slug`, `openai_schema`, `execute`.
#
# `execute` NUNCA levanta. Erro vira JSON curto e nomeado, que o modelo lê e trata. Um turno não
# pode morrer porque uma ferramenta falhou.
class Autonomia::Agents::Tools::Bound
  include ::Autonomia::Agents::Tools::LeituraDaPronta
  include ::Autonomia::Agents::Tools::SoConsulta

  AsyncConfig = ::Autonomia::Agents::Tools::AsyncConfig

  MAX_OUTPUT_CHARS = 8_000
  # Recusas que querem dizer "a conversa já tem uma execução" (#585): o `Delivery` guarda o fato, e o
  # especialista conta ao principal que a cotação existe, em vez de "nada abriu".
  EXECUCAO_EXISTENTE = %w[execucao_ja_aberta_neste_turno execucao_ja_em_andamento].freeze

  # Cortar em silêncio entrega ao modelo um pedaço que PARECE inteiro — o mesmo
  # defeito que fazia o Guia contar a amostra como se fosse o total. Cortando,
  # ele precisa saber que cortou, e o aviso cabe dentro do teto.
  AVISO_DE_CORTE = ' […cortado por tamanho: o que veio acima está incompleto. Peça de novo, mais ' \
                   'específico, em vez de tratar isto como a resposta inteira.]'.freeze

  # Todas as ferramentas ligadas a este agente, na ordem: primeiro as cadastradas (por id),
  # depois as nativas (na ordem do catálogo).
  # `especialista` é quem vai usar o catálogo, quando é um especialista (`Specialist#tools`); o
  # principal (`Answerer`) monta sem ele.
  # #2858: a ferramenta pronta (uma fonte do catálogo) entra só com a flag dela e fora da Lia (`FerramentasProntas.no_turno?`).
  def self.for_agent(agent, especialista: nil)
    records = agent.tools.enabled.order(:id).select { |record| ::Autonomia::FerramentasProntas.no_turno?(record, agent) }
                   .map { |record| new(record: record, agent: agent) }
    natives = Autonomia::Agents::Tools::Registry.for_agent(agent)
                                                .map { |klass| new(native: klass, agent: agent, especialista: especialista) }
    records + natives
  end

  def initialize(agent:, record: nil, native: nil, especialista: nil)
    @agent = agent
    @record = record
    @native = native
    @especialista = especialista
  end

  def slug
    (@record&.slug || @native&.slug).to_s
  end

  # A nativa recebe o agente: o formulário de cotação é montado a partir do que a conta conectou. E
  # o especialista: cada um vê o formulário do seu ramo (chat#591).
  def openai_schema
    @record ? @record.openai_schema : @native.openai_schema(@agent, especialista: @especialista)
  end

  def native?
    @native.present?
  end

  # A ferramenta é assíncrona? Só nativa pode ser: a HTTP cadastrada pelo dono da conta não tem como
  # declarar o contrato start/poll.
  def async?
    native? && @native.async?
  end

  # Só nativa pode passar a conversa (Native::Base.passa_a_conversa?); a HTTP do dono da conta não tem como.
  def passa_a_conversa?
    native? && @native.passa_a_conversa?
  end

  # O prazo da HTTP cadastrada (a nativa cuida do dela), para a espera na ligação (#3642 A1, Voz::Ferramentas#espera).
  def timeout_seconds = @record&.timeout_seconds

  # #2918: a nativa declara se escreve (`Native::Base.escreve?`); a HTTP cadastrada escreve fora do GET; a pronta só
  # consulta. Com as rodadas das prontas, a que escreve roda uma vez por turno (`UmaEscritaPorTurno`).
  def escreve? = native? ? @native.escreve? : !@record.pronta? && @record.http_method.to_s.upcase != 'GET'

  # -> String para o modelo.
  #
  # `delivery` é o contexto do turno de atendimento (conversa + vínculo do agente). Vem por CHAMADA
  # e não pela construção, para funcionar igual no caminho do principal e no do especialista.
  # `operador` é quem está pedindo, quando a ferramenta age em nome de uma pessoa (#568).
  # `turno`: só para o `Idempotency-Key` da ferramenta HTTP, quando ela roda sem `delivery` (o ajudante, #1430).
  def execute(call, delivery: nil, operador: nil, turno: nil)
    args = JSON.parse(call['arguments'].presence || '{}')
    output = if async?
               accept_async(args, delivery)
             else
               native? ? run_native(args, delivery, operador) : run_http(args, delivery, turno, call)
             end
    cabendo(output)
  rescue JSON::ParserError
    recusar('invalid_tool_arguments', delivery)
  end

  # Quanto a saída pode ter. O padrão é o do atendimento. As que leem para o Guia dizem o delas (`max_saida`, #4082): cada ida
  # ao modelo custa segundos à pessoa, e dez leituras curtas não cobrem um mês de conversas.
  def max_saida = @native.try(:max_saida) || MAX_OUTPUT_CHARS

  # Cortar a saída em silêncio entrega ao modelo um JSON partido que parece
  # inteiro — o mesmo defeito que fazia o Guia contar a amostra como se fosse o
  # total. Cortando, ele precisa saber que cortou.
  def cabendo(output)
    texto = output.to_s
    # O aviso entra DENTRO do teto, não depois dele: o teto existe para uma
    # ferramenta não comer o contexto, e um aviso que o estoura desmente o teto.
    texto.length <= max_saida ? texto : "#{texto[0, max_saida - AVISO_DE_CORTE.length]}#{AVISO_DE_CORTE}"
  end

  # O texto que o modelo lê quando a ferramenta HTTP falha, SEM registrar recusa: é o que o teste da
  # tela mostra (#1425). O atendimento usa `recusa_http`, que registra e devolve este mesmo texto.
  def texto_da_recusa_http(erro)
    categoria, status = http_error_code(erro.message)
    ::Autonomia::Agents::Tools::Recusa.saida(categoria, detalhe: status, resposta: erro.try(:trecho))
  end

  # A categoria da mesma recusa (`tool_http_error`, `tool_execution_error`): o código com que a consulta em segundo
  # plano fecha a linha (#1430, `HttpAssincronaJob`).
  def categoria_da_recusa_http(erro)
    http_error_code(erro.message).first
  end

  # #1430 (desenho D): O PRÉ-DISPARO DA RODADA. Quem executa as chamadas do modelo (`Answerer`, `Specialists::Runner`)
  # abre a janela da rodada (`ConsultaNoTurno.nova_rodada`) e dispara antes TODAS as consultas HTTP em segundo plano
  # dela, e só depois espera cada uma: assim elas correm juntas, na mesma janela. A execução de cada chamada toma o
  # disparo dela (o `call_id`). Não levanta: argumento que não é JSON ou não converte fica para a execução da chamada
  # recusar, e a falha de infraestrutura (banco, Redis) fica registrada no disparo (`ConsultaNoTurno#disparar`), que a
  # execução recusa.
  def disparar(call, turno:)
    return if native? || !::Autonomia::Agents::Tools::ConsultaNoTurno.aplica?(@record, turno)

    consulta(JSON.parse(call['arguments'].presence || '{}'), turno, call).disparar(pre_disparo: true)
  rescue JSON::ParserError, ::Autonomia::Agents::Tools::HttpExecutor::ValorRecusado
    nil
  end

  private

  # ASSÍNCRONA: não executa nada aqui. Registra a execução como `pending` e devolve ao modelo uma
  # confirmação curta, para ele avisar o cliente na MESMA resposta. Depois da última rodada de
  # ferramentas, `ResponsesClient#create_with_tool_executor` faz a ida final sem `tools` (o especialista
  # de cotação tem seis rodadas, #585; os demais agentes, uma).
  #
  # Fica em `pending` de propósito: quem promove para `running` e enfileira é o Responder, DEPOIS de
  # a entrega do turno começar. Se o turno morrer (a segunda chamada ao modelo estoura, ou a
  # instrução emite o sinal de silêncio), a execução é descartada e o portal nunca é chamado — em vez
  # de o cliente receber uma cotação do nada, sem nunca ter ouvido "vou cotar".
  def accept_async(args, delivery)
    refusal = async_refusal(delivery)
    return recusar(refusal, delivery) if refusal

    # SEM `operador`, de propósito (#568). A assíncrona não executa aqui: ela é
    # aceita, e a execução acontece depois, noutro processo, reconstruída do
    # registro no banco (`AsyncRunJob`: `native.new(agent:, params:, run:)`).
    # `operador` é um objeto do TURNO — a pessoa logada, com a sessão dela — e
    # não sobrevive a essa travessia. Passá-lo aqui faria a ferramenta enxergar
    # quem pediu no aceite e perder no momento de agir: falha silenciosa, só
    # que mais tarde e mais difícil de achar. Ferramenta que precisa da pessoa
    # tem que ser síncrona.
    ferramenta = @native.new(agent: @agent, params: args, delivery: delivery)
    faixa = ferramenta.faixa.to_s
    return recusar('execucao_ja_aberta_neste_turno', delivery) if turn_already_opened?(delivery, faixa)

    antecipado = precheck_native(ferramenta)
    return recusar_pela_conferencia(antecipado, delivery) if antecipado

    abrir_e_registrar(args, pedido_native(ferramenta), delivery, faixa)
  rescue StandardError => e
    Rails.logger.warn("[autonomia][tool] async accept failed slug=#{slug} #{e.class}")
    recusar('tool_execution_error', delivery)
  end

  # TODA RECUSA EM JSON DESTE ARQUIVO PASSA POR AQUI (entrega 6; a da conferência, que é texto,
  # passa logo abaixo), e daqui vai para `Tools::Recusa`, que registra — qual
  # conversa, qual agente, o motivo e o que faltava — e monta o JSON que o modelo lê. Não existe outro
  # `{ error: ... }` neste arquivo: `recusa_guarda_spec` reprova quem escrever um. Antes, o agente
  # recusava e não deixava rastro nenhum; em 08/09/2026 uma cotação não abriu e ninguém soube por quê.
  def recusar(codigo, delivery, detalhe: nil, resposta: nil)
    # Só a nativa (#1430): uma ferramenta HTTP de um especialista comum não é cotação.
    delivery.marcar_cotacao_existente if native? && EXECUCAO_EXISTENTE.include?(codigo) && delivery.respond_to?(:marcar_cotacao_existente)
    ::Autonomia::Agents::Tools::Recusa.para_modelo(codigo, slug: slug, delivery: delivery,
                                                           agente: @agent, detalhe: detalhe, resposta: resposta)
  end

  # A recusa da conferência tem forma própria: o modelo recebe TEXTO (o que perguntar ao cliente),
  # não JSON. A ferramenta pode devolver só a frase (String) ou uma `Native::Conferencia`, com o
  # motivo e a lista do que faltou — é essa lista que o registro leva. Sem ela, "faltam dados" no
  # registro não diria QUAIS, e quais é o que se quer saber.
  def recusar_pela_conferencia(conferencia, delivery)
    ::Autonomia::Agents::Tools::Recusa.registrar(
      conferencia.try(:motivo) || 'conferencia_recusou', slug: slug, agente: @agent, faltando: conferencia.try(:faltando),
                                                         recusados: conferencia.try(:recusados),
                                                         conversa: ::Autonomia::Agents::Tools::Recusa.conversa_de(delivery)
    )
    conferencia.to_s
  end

  # O MESMO PEDIDO COM OUTRO NOME NO TURNO recusa; o repetido de outra mensagem também; o que o índice recusou, idem.
  # Aberta, a execução fica registrada no turno e o modelo lê o aceite.
  def abrir_e_registrar(args, pedido, delivery, faixa)
    return recusar('execucao_ja_aberta_neste_turno', delivery) if mesmo_pedido_no_turno?(delivery, faixa, pedido)

    run, repetida = abrir(args, pedido, delivery, faixa)
    return recusar_pela_repeticao(repetida, delivery) if repetida
    return recusar('execucao_ja_em_andamento', delivery) if run.blank?

    delivery.register(run)
    @native.accepted_message
  end

  # Compara com a última consulta e abre, na mesma seção crítica (entrega 10): -> [run, repetida].
  def abrir(args, pedido, delivery, faixa)
    ::Autonomia::Agents::ToolRun.abrir_ou_repetida(
      agent: @agent, slug: slug, arguments: args, pedido: pedido,
      scope: { conversation_id: delivery.conversation.id, agent_inbox_id: delivery.agent_inbox&.id,
               origin_message_id: delivery.origin_message_id, faixa: faixa }
    )
  end

  # "E AÍ, SAIU?" NÃO ABRE COTAÇÃO NOVA (entrega 10). O pedido tem os mesmos dados da última consulta
  # que ainda conta — rodando, ou encerrada com entrega há pouco —, então nenhuma execução é aberta:
  # o modelo recebe o estado dela e responde ao cliente sobre o andamento. Registrado como recusa
  # (entrega 6), com o motivo próprio. NENHUMA linha aqui lê a frase do cliente: quem distingue
  # "e aí?" de "quero mudar a franquia" é o modelo; o código compara dados, e dado diferente abre.
  def recusar_pela_repeticao(run, delivery)
    delivery.marcar_cotacao_existente
    ::Autonomia::Agents::Tools::Recusa.registrar(
      ::Autonomia::Agents::Tools::PedidoRepetido::MOTIVO, slug: slug, agente: @agent, onde: 'aceite',
                                                          conversa: ::Autonomia::Agents::Tools::Recusa.conversa_de(delivery)
    )
    ::Autonomia::Agents::Tools::PedidoRepetido.new(run).to_s
  end

  # A conferência da própria ferramenta, ainda no turno, na instância já montada — e o invariante
  # que `bound_async_spec` guarda continua valendo onde ele importa: o que não pode segurar o turno é
  # o TRABALHO (`start`, com o teto de 60 s do conector), não uma conferência que não toca no portal
  # e tem teto de 10 s. Falha aqui é nil: aceita e segue.
  def precheck_native(ferramenta)
    ferramenta.precheck.presence
  rescue StandardError => e
    Rails.logger.warn("[autonomia][tool] precheck falhou slug=#{slug} #{e.class}")
    nil
  end

  # A identidade do pedido, da mesma instância (a conferência é uma só). Falha aqui é nil: sem
  # identidade não se barra — o custo é a duplicata que já existia, nunca uma cotação a menos.
  def pedido_native(ferramenta)
    ferramenta.pedido.presence
  rescue StandardError => e
    Rails.logger.warn("[autonomia][tool] pedido falhou slug=#{slug} #{e.class}")
    nil
  end

  # Por que a ferramenta assíncrona NÃO pode ser aceita agora, ou nil. Códigos curtos: o modelo lê,
  # entende que não vai acontecer e explica ao cliente com as próprias palavras.
  def async_refusal(delivery)
    return 'async_indisponivel_nesta_superficie' if delivery&.conversation.blank?
    # O TURNO DE UM EVENTO DA COTAÇÃO NÃO ABRE COTAÇÃO (PR C): quem o acionou foi o sistema, não a pessoa.
    return 'turno_de_evento' if delivery.try(:turno_de_evento?)
    return 'async_desligado' unless AsyncConfig.enabled?(@agent)

    nil
  end

  # Retry do turno (o settle do ReplyJob reexecutou e o modelo pediu a mesma ferramenta de novo):
  # não abre outra. Uma mensagem NOVA do cliente tem outro `origin_message_id` e passa — e aí o
  # supersede do `open!` é o comportamento certo, porque o pedido mudou. Por faixa: no mesmo turno a
  # cotação de auto e a de residencial abrem as duas.
  def turn_already_opened?(delivery, faixa)
    ::Autonomia::Agents::ToolRun.opened_for_turn?(delivery.conversation.id, slug,
                                                  delivery.origin_message_id, faixa)
  end

  # O MESMO PEDIDO COM OUTRO NOME, NO MESMO TURNO (revisão da chat#615): o modelo chamou duas vezes com os mesmos dados
  # e nomes diferentes para o bem. Os dados decidem (`pedido`, o digest que o adapter devolveu), nunca o nome. Lê as
  # execuções que ESTE turno abriu, em memória: a `pending` daqui é deste turno, e não uma órfã de outro processo.
  def mesmo_pedido_no_turno?(delivery, faixa, pedido)
    return false if pedido.blank?

    ramo = ::Autonomia::Insurance::Faixa.ramo(faixa)
    delivery.runs.any? { |run| run.slug == slug && run.pedido == pedido && ::Autonomia::Insurance::Faixa.ramo(run.faixa) == ramo }
  end

  # #1430 (desenho D): com a flag `agente_ferramenta_em_segundo_plano` e uma conversa, a chamada sai do turno e o turno
  # espera por ela (`ConsultaNoTurno`). Sem uma ou outra, síncrona, como sempre. O ajudante chega aqui sem `delivery` e
  # com o turno do principal: segue o mesmo desenho, com o turno do principal.
  # A falha HTTP que chega na janela levanta o mesmo `HttpExecutor::Error` do síncrono: a mesma recusa, registrada.
  def run_http(args, delivery, turno, call = {})
    entrega = turno || delivery
    return consulta_no_turno(args, entrega, call) if ::Autonomia::Agents::Tools::ConsultaNoTurno.aplica?(@record, entrega)

    # #2858: a pronta executa pela fonte do catálogo (`FerramentasProntas::Execucao`), que nunca levanta.
    ::Autonomia::FerramentasProntas.executor_para(@record, params: args, turno: entrega).call
  rescue Autonomia::Agents::Tools::HttpExecutor::Error => e
    recusa_http(e, delivery)
  end

  # Valor que não converte para o tipo é a mesma recusa do síncrono. O erro de infraestrutura no meio da consulta chega
  # aqui como `HttpExecutor::Error` (`ConsultaNoTurno#resultado`): a recusa nomeada, sem derrubar o turno.
  def consulta_no_turno(args, entrega, call)
    consulta(args, entrega, call).resultado
  rescue Autonomia::Agents::Tools::HttpExecutor::ValorRecusado => e
    recusa_http(Autonomia::Agents::Tools::HttpExecutor::Error.new("tool_execution_error: #{e.message}"), entrega)
  end

  # Quem fala nesta conversa é o principal do vínculo (a ferramenta pode ser de um ajudante): a execução é dele.
  def consulta(args, turno, call)
    ::Autonomia::Agents::Tools::ConsultaNoTurno.new(tool: @record, agente: turno.agent_inbox&.agent || @agent, turno: turno, args: args,
                                                    chamada: call.to_h['call_id'])
  end

  def recusa_http(erro, delivery)
    categoria, status = http_error_code(erro.message)
    recusar(categoria, delivery, detalhe: status, resposta: erro.try(:trecho))
  end

  # Defesa na FRONTEIRA com o modelo. Hoje a mensagem do executor é segura ("tool_http_error:
  # 404 Not Found" — só status e frase padrão do HTTP), mas repassá-la inteira é uma porta aberta:
  # basta alguém, um dia, incluir corpo de resposta ou URL na exceção para vazar sem ninguém notar.
  # Aqui só passa o que é útil ao modelo e comprovadamente inócuo: a CATEGORIA do erro e o status
  # numérico. Texto livre da mensagem é descartado; o trecho do corpo de um 4xx (#1425) vem em campo
  # próprio, já higienizado pelo executor (`HttpExecutor::Error#trecho`). -> [categoria, status ou nil].
  def http_error_code(message)
    text = message.to_s
    kind = text.split(':').first.to_s.strip.presence || 'tool_http_error'
    kind = 'tool_http_error' unless kind.match?(/\A[a-z_]+\z/)
    [kind, text[/\b([1-5]\d{2})\b/, 1]]
  end

  # A nativa carrega credencial e assinatura; a mensagem da exceção pode conter requisição assinada.
  # Por isso o rescue é largo e a saída é um código, nunca `e.message`.
  def run_native(args, delivery, operador = nil)
    @native.new(agent: @agent, params: args, delivery: delivery, operador: operador, especialista: @especialista).call
  rescue StandardError => e
    Rails.logger.warn("[autonomia][tool] native failed slug=#{slug} #{e.class}")
    recusar('tool_execution_error', delivery)
  end
end
