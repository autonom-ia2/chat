# MOTOR da ferramenta assíncrona (#313): submete, consulta de tempos em tempos, publica.
#
# NÃO SEGURA WORKER. Cada execução é curta (uma submissão ou uma consulta) e se re-agenda com
# `set(wait:)` até acabar — mesmo desenho de `EmailCampaigns::Ai::PollJob`, que já roda em
# produção. Dormir os ~90s da cotação dentro do job seria pior do que parece: o Sidekiq desta
# instalação tem `:timeout: 25` de shutdown, então TODO deploy mataria a espera no meio, e o
# `:max_retries: 3` reexecutaria o job do zero — o que aqui significa cotar de novo na
# seguradora, com custo e duplicidade no portal do corretor.
#
# O `advance` CAPTURA o `StandardError` do trabalho e o encaminha para nova tentativa ou desfecho.
# Deixar o Sidekiq reexecutar refaria o `start`; aqui uma falha ou é uma nova tentativa controlada
# (dentro do prazo) ou é o fim com um desfecho honesto ao cliente. Silêncio nunca é opção: o cliente
# está esperando. O que está fora do `advance` (as guardas de `stop?`) e uma falha
# dentro do próprio tratamento (`retry_or_fail`) podem propagar; e o sinal de desligamento
# (`Sidekiq::Shutdown`, um `Interrupt`) passa, de propósito — ver `tentar_start`.
#
# O MOTOR SÓ PUBLICA ARQUIVO (PR C). Onde ele publicaria texto — o aviso de que começou, a recusa do envio, o
# desfecho —, ele dispara um EVENTO (`Tools::Evento`), e quem fala com o cliente é a Lia, num turno de modelo.
class Autonomia::Agents::Tools::AsyncRunJob < ApplicationJob
  queue_as :medium

  AsyncConfig = ::Autonomia::Agents::Tools::AsyncConfig
  ToolRun = ::Autonomia::Agents::ToolRun
  Telemetria = ::Autonomia::Agents::Tools::TelemetriaDoEnvio

  # Marca nossa, gravada no handle junto com o que a ferramenta devolveu. É ela que diz "já
  # submeti" — não o conteúdo do handle. Sem isso, uma ferramenta que devolvesse nil ou {} faria a
  # passada seguinte chamar `start` DE NOVO, até 60 vezes: 60 cotações reais no portal.
  # O nome mora no modelo desde a entrega 5: o varredor e o desfecho leem a marca para saber se um
  # envio ficou incerto.
  SUBMITTED_KEY = ToolRun::SUBMITTED_KEY
  # MESMA IDEIA DO `SUBMITTED_KEY`, para o outro extremo da execução. O encerramento publica e só
  # DEPOIS `finish!` registra o desfecho: um sinal de shutdown no meio (deploy) deixaria a execução
  # em `running`, e o retry do Sidekiq reentraria. A marca é gravada ANTES de publicar.
  #
  # HONESTIDADE SOBRE O QUE ESTÁ PROVADO: não consegui reproduzir essa reentrada em teste — forçar
  # o status de volta para `running` não faz o job reentrar no encerramento. O spec trava que a
  # marca é gravada (pega a remoção acidental); a proteção contra o retry é raciocínio, como era a
  # do `SUBMITTED_KEY` quando ele nasceu.
  #
  # Desde a entrega 8 quem a DEFINE é `Tools::Encerramento`, dono do encerramento inteiro
  # (o varredor fecha pelo mesmo caminho). O nome continua aqui porque ela é uma das MARCAS do motor.
  CLOSED_KEY = ::Autonomia::Agents::Tools::Encerramento::CLOSED_KEY

  # A LINHA MUDOU DE DONO no meio da passada: um pedido novo a supersedeu, ou outro processo com a
  # mesma execução (o Sidekiq re-enfileira o job no hard shutdown, e o antigo pode estar vivo noutro
  # host por alguns milissegundos) anotou a intenção seguinte. Esta passada PARA — sem chamar o
  # portal, sem gravar, sem se reagendar: quem tem a linha agora é quem decide. Levantada pelas
  # escritas com compare-and-set de `submeter`.
  MudouDeDono = Class.new(StandardError)

  def perform(run_id, attempt = 0)
    run = ToolRun.find_by(id: run_id)
    return if run.blank? || !run.running?

    native = ::Autonomia::Agents::Tools::Registry.find(run.slug)
    return if stop?(run, native, attempt.to_i)

    notify_start(run, attempt.to_i)
    advance(run, native, attempt.to_i)
  end

  private

  # Motivos para NÃO dar mais um passo. Verificados antes de qualquer chamada ao portal — cada passo
  # é uma cotação de verdade, com custo e registro na seguradora.
  def stop?(run, native, attempt)
    if native.blank?
      fail_run(run, nil, 'ferramenta_indisponivel')
    elsif run.agent.blank?
      fail_run(run, native, 'agente_indisponivel')
    # O operador puxou o freio (kill-switch da conta, agente desligado, conversa fora da allowlist
    # de piloto) DEPOIS do disparo. Sem esta guarda o job seguiria cotando por até 60 tentativas
    # contra a vontade de quem desligou.
    # #3719 decisão 16: a pausa ou o bloqueio que veio DEPOIS do pedido não corta a cotação que já começou.
    elsif (vinculo = ::Autonomia::Agents::Operate.authorized_agent_inbox(run.conversation, iniciado_em: run.created_at)).blank?
      block_run(run)
    # #1433: a conversa mudou de dono (passou para a área): quem pode falar agora é outro vínculo, e a publicação
    # recusaria no fim (AutorizacaoDaExecucao#mesmo_vinculo?). Para já, sem consultar o portal de novo.
    elsif dono_mudou?(run, vinculo)
      block_run(run, 'vinculo_mudou')
    elsif run.expired? || attempt >= AsyncConfig::MAX_ATTEMPTS
      fail_run(run, native, 'prazo_esgotado')
    else
      return false
    end
    true
  end

  # O TURNO FICOU EM SILÊNCIO (o modelo emitiu o sinal de silêncio, a IA falhou, ou a porta de engajamento
  # fechou) e a consulta começa agora: o evento de começo, e a Lia diz à pessoa que pegou o pedido. Sem isto, o
  # cliente que se despede na mesma mensagem em que pede a cotação recebe zero confirmação e, um minuto depois,
  # uma cotação caindo do nada.
  #
  # SÓ NA PRIMEIRA PASSADA, e só sem mensagem publicada: a execução que atravessou o deploy já recebeu o aviso de
  # espera da versão anterior (`sequence` positivo) e não ganha um segundo. O slot do evento segura o retry.
  # Cortesia: o que levantar aqui vira log e a passada segue — a cotação vale mais que o aviso.
  def notify_start(run, attempt)
    return unless run.notify_customer && run.sequence.zero? && attempt.zero?

    ::Autonomia::Agents::Tools::Evento.disparar(run, ::Autonomia::Agents::Tools::Evento::COMECO)
  rescue StandardError => e
    Rails.logger.warn("[autonomia][tool][async] evento de começo falhou run=#{run.id} #{e.class}")
  end

  # Submete (primeira passada) ou consulta (demais). A ferramenta é instanciada a cada
  # execução: ela resolve conexão e credencial sozinha, e nada disso trafega pelo Redis.
  def advance(run, native, attempt)
    tool = ferramenta(run, native)
    return submeter(run, native, tool, attempt) unless submitted?(run)

    apply(run, native, tool.poll(handle: tool_handle(run), attempt: attempt), attempt)
  rescue MudouDeDono => e
    Rails.logger.warn("[autonomia][tool][async] run=#{run.id} slug=#{run.slug} passada abandonada: #{e.message}")
  rescue StandardError => e
    # NUNCA ecoar e.message: a exceção pode carregar requisição assinada ou texto vindo do
    # portal. Só a classe vai ao log; ao cliente vai o que a Lia disser sobre o desfecho.
    Rails.logger.warn("[autonomia][tool][async] run=#{run.id} slug=#{run.slug} #{e.class}")
    retry_or_fail(run, native, attempt)
  end

  # A SEGUNDA PORTA DE RECUSA (entrega 6) mora na telemetria junto com as outras linhas do envio.
  def registrar_recusa(run, handle)
    Telemetria.recusa_do_start(run: run, handle: handle)
  end

  # A ORDEM QUE PROTEGE O DINHEIRO (entrega 5; era a janela #337). Entre `tool.start` e o registro do
  # número não há atomicidade: um deploy no meio (o Sidekiq desta instalação re-enfileira o job no
  # hard shutdown, depois dos 25 s de `:timeout`) deixava a cotação feita no portal e não registrada,
  # e a passada seguinte cotava de novo — até 60 vezes, sem ninguém saber.
  #
  # Agora: anota a INTENÇÃO com contador, submete, anota o NÚMERO. Quem volta e encontra intenção sem
  # número sabe que PODE ter enviado — e tenta no máximo mais UMA vez, marcando a execução como
  # possivelmente duplicada (`ToolRun.possivelmente_duplicadas` lista). Na terceira intenção, para:
  # cotar duas vezes é bagunça no portal do corretor; três seria negligência.
  #
  # O que `start` levanta decide o destino da intenção, e a fronteira é a CHAMADA PAGA
  # (`tentar_start`): falha antes dela, ou com o portal dizendo que recusou, apaga a intenção — o
  # login do portal falha sozinho de vez em quando, e a anotação não pode virar sentença de "já foi"
  # e travar a conversa. Falha DEPOIS de a chamada sair, sem o portal dizer nada (timeout, 502,
  # resposta ilegível), mantém a intenção: o portal pode ter cotado.
  #
  # As duas escritas são compare-and-set sobre a intenção que esta passada leu (`MudouDeDono`).
  MAXIMO_DE_INTENCOES = 2

  def submeter(run, native, tool, attempt)
    intencao = run.intencoes + 1
    return fail_run(run, native, 'envio_incerto') if intencao > MAXIMO_DE_INTENCOES

    anotar_intencao!(run, atual: intencao - 1, para: intencao)
    handle = tentar_start(run, tool, intencao)
    registrar_recusa(run, handle)
    registrar_numero!(run, handle, intencao)
    reschedule(run, attempt)
  end

  # Grava `para` no lugar de `atual` — só se a linha ainda estiver em `atual` e sem número (a posse).
  # Serve para anotar (0→1, 1→2) e para voltar atrás quando o portal disse que não fez (1→0, 2→1).
  # A marca de duplicata é MONOTÔNICA enquanto a execução vive: voltar de 2 para 1 a MANTÉM, porque a
  # primeira chamada continua incerta (é por isso que a intenção 1 ficou) — tirá-la apagava a marca
  # que um desfecho concorrente acabava de gravar (Codex, rodada 3). Só a volta a zero a tira: a
  # única chamada feita falhou com certeza.
  def anotar_intencao!(run, atual:, para:)
    gravou = run.merge_handle!(marcas_de_intencao(para), remover: para.zero? ? MARCAS_DE_INTENCAO : [],
                                                         intencao: atual)
    raise MudouDeDono, "intenção #{atual}→#{para} não gravou" unless gravou
    return unless para > 1

    Rails.logger.warn("[autonomia][tool][async] possivelmente duplicada run=#{run.id} slug=#{run.slug} intencao=#{para}")
  end

  def marcas_de_intencao(numero)
    return {} if numero.zero?
    return { ToolRun::INTENCOES => numero } if numero == 1

    { ToolRun::INTENCOES => numero, ToolRun::POSSIVELMENTE_DUPLICADA => true }
  end

  # O que `start` levanta decide o destino da intenção:
  #   - `Native::EnvioIncerto`: a ferramenta chamou o portal e ninguém disse se valeu. A intenção
  #     FICA; a passada seguinte tenta no máximo mais uma vez, marcada.
  #   - qualquer outro `StandardError`: a falha veio ANTES da chamada paga (login, conexão ausente,
  #     validação) ou o portal DISSE que não fez. A intenção volta ao que era.
  #   - `Sidekiq::Shutdown` é `Interrupt`, não `StandardError`: no desligamento nada aqui roda, e é
  #     assim que a intenção sobrevive ao caso para o qual ela existe. Um `rescue Exception` a
  #     apagaria exatamente ali; `intencao_de_envio_spec` reprova.
  # Nos dois primeiros casos a exceção segue para `advance`, que decide entre tentar de novo e
  # desistir.
  def tentar_start(run, tool, intencao)
    tool.start
  rescue ::Autonomia::Agents::Tools::Native::EnvioIncerto => e
    Telemetria.falha_do_start(run: run, intencao: intencao, o_que: 'envio incerto', motivo: e.motivo)
    raise
  rescue StandardError => e
    # A FALHA COMUM TAMBÉM VAI PARA O LOG: sem esta linha, a cotação que não saiu por recusa do
    # serviço sumia sem rastro e o diagnóstico virava adivinhação (20/09/2026).
    Telemetria.falha_do_start(run: run, intencao: intencao, o_que: 'start falhou',
                              motivo: Telemetria.rotulo(e))
    anotar_intencao!(run, atual: intencao, para: intencao - 1)
    raise
  end

  # O NÚMERO, guardado pela mesma intenção. Se não grava, outro processo passou na frente ou a
  # execução morreu: a cotação que este `start` abriu fica sem registro nosso — e é por isso que a
  # marca de duplicata é gravada por quem anota a SEGUNDA intenção, não por quem chega por último.
  def registrar_numero!(run, handle, intencao)
    return if run.record_attempt!(handle: submitted_handle(handle), intencao: intencao)

    raise MudouDeDono, "número da intenção #{intencao} não gravou"
  end

  def apply(run, native, progress, attempt)
    resultados = Array(progress&.deliveries).map { |entrega| [entrega, deliver(run, entrega)] }
    run.record_attempt!(handle: merged_handle(progress&.handle))

    if progress.nil? || progress.failed?
      fail_run(run, native, progress&.failure_code)
    elsif progress.done? && !arquivo_recusado?(resultados)
      finish_done(run, native, progress.evento)
    else
      reschedule(run, attempt, curto: progress.confirmar_logo?)
    end
  end

  # -> alguma entrega de ARQUIVO desta passada voltou do publicador sem ser aceita? Quando sim, a
  # passada `done` não encerra a execução: `apply` a reagenda, e a ferramenta decide na passada
  # seguinte se gera o arquivo de novo (na cotação, `InsuranceQuote::Comparativo#fechar`, com teto).
  # Desde 13/09/2026 o publicador não manda o link no lugar do arquivo que não baixou, e é por aqui que
  # esse download chega à nova tentativa.
  #
  # Desde a PR C toda entrega é arquivo (`Progress` descarta o texto); a pergunta continua pela forma, por
  # cinto: o que não é entrega de arquivo não segura o `done`.
  def arquivo_recusado?(resultados)
    resultados.any? do |entrega, resultado|
      ::Autonomia::Agents::Tools::EntregaDeArquivo.de(entrega) && !resultado.aceita?
    end
  end

  # Entrega da FERRAMENTA (um arquivo). Conta como entregue tanto a publicada quanto a ADIADA — a adiada fica
  # com o `AsyncPublishJob`, e tratá-la como "nada entregue" faria o desfecho sair como falha ao lado do
  # arquivo que estava a caminho. O job adiado ainda
  # pode recusá-la depois (autorização caída, erro de banco), e nada aqui fica sabendo; o que a rodada 2
  # da fatia 1 do PDF rápido tirou desse caminho foi o download, que o publicador faz antes de adiar.
  # `entrega` é a forma serializada de uma entrega de arquivo (o comparativo, entrega 11).
  #
  # DUAS ANOTAÇÕES, A MESMA PERGUNTA (entrega 8a): o contador diz QUANTAS entregas o publicador
  # aceitou, e o registro do aceite (`Tools::EntregaAceita`) diz QUAIS. As duas anotações acontecem no ACEITE,
  # não na emissão: o handle da ferramenta só vai ao banco no
  # `record_attempt!` seguinte.
  def deliver(run, entrega)
    result = ::Autonomia::Agents::Tools::EntregaAceita.registrar(run, entrega, publish(run, entrega))
    run.record_delivery! if result.aceita?
    result
  end

  # TERMINOU (`done`): o evento de desfecho sai por `Tools::Encerramento#concluir` e só então a linha fecha. O
  # evento que a própria consulta trouxe (a recusa do envio, `Progress#evento`) tem precedência; sem ele, o
  # encerramento escolhe pelo que o cliente tem em mãos.
  #
  # `run.reload` pelo mesmo motivo de `fail_run`: a decisão lê o contador e a lista do aceite do banco.
  def finish_done(run, native, evento = nil)
    run.reload
    ::Autonomia::Agents::Tools::Encerramento.new(run: run, native: native) { |entrega| publish(run, entrega) }.concluir(evento)
    run.finish!('done')
  end

  # ACABAR SEM FECHAR TAMBÉM É UM DESFECHO, E QUEM DECIDE O QUE AINDA VALE É A FERRAMENTA. Em
  # 08/09/2026 uma cotação entregou cinco preços, estourou o prazo, e a conversa simplesmente parou,
  # sem comparativo e sem uma palavra. A correção de então condicionou o encerramento a
  # `delivered_count` positivo, e sobrou o defeito simétrico (Codex, entrega 8, P2): com o prazo
  # vencendo ANTES da primeira entrega, um arquivo já gerado morre no handle e o cliente lê "não
  # consegui" ao lado de um PDF que existia.
  #
  # Agora o encerramento é SEMPRE oferecido à ferramenta, e o filtro mora nela, que é quem sabe o que
  # tem em mãos: `closing_deliveries` não pede comparativo sem preço (`InsuranceQuote::Fecho`), então a
  # execução que morre sem preço nenhum fecha com o evento de falha e sem pedir nada ao portal.
  #
  # Quem acaba com intenção anotada e sem número (entrega 5) fica marcado para a lista do corretor,
  # seja qual for o código do desfecho: prazo esgotado ou terceira intenção, a cotação pode existir.
  # Quem marca é o `finish!`, no mesmo comando que encerra — uma intenção anotada por outro processo
  # no meio não escapa. Aqui só se RECARREGA: o evento de desfecho sai do estado do banco, não de uma
  # leitura velha (um objeto que ainda diz "intenção sem número" quando outro processo já registrou).
  def fail_run(run, native, code)
    run.reload
    encerrar(run, native) if native.present?
    run.finish!('failed', failure_code: code.presence || 'tool_failed')
  end

  # O ENCERRAMENTO É UM SÓ, e mora em `Tools::Encerramento` (entrega 8): a mesma sequência — adquirir
  # a marca, oferecer as entregas à ferramenta, disparar o evento de desfecho — vale para o VARREDOR, que fecha
  # a linha quando ESTA corrente de jobs se rompe.
  #
  # Aqui a publicação ESPERA a cadeia de entrega humanizada do turno e re-agenda a adiada — é o que
  # `publish` faz, e é por isso que quem publica é quem chama.
  def encerrar(run, native)
    ::Autonomia::Agents::Tools::Encerramento
      .new(run: run, native: native) { |entrega| publish(run, entrega) }
      .encerrar
  end

  # A ferramenta montada para trabalhar FORA do turno: com a LINHA (é pelo `delivery_token` dela que
  # se monta a identidade de cada entrega) e SEM `delivery`, de propósito: a presença do `delivery`
  # é o que diz "dentro do turno" para quem escolhe a sessão por ela.
  #
  # QUEM LÊ A LINHA É O FECHO DA COTAÇÃO (entrega 8a): com ela a ferramenta monta a identidade de
  # cada entrega que emite (`EntregaPublicada.token_de`) e, no encerramento, pergunta ao registro do
  # ACEITE (`EntregaAceita`) o que o publicador assumiu. Nasce com padrão `nil` em `Native::Base`, e
  # quem não a usa não muda de comportamento.
  def ferramenta(run, native)
    native.new(agent: run.agent, params: run.arguments, run: run)
  end

  # Parada por decisão do operador: sem evento e sem mensagem ao cliente. Falar aqui seria furar exatamente o
  # gate que mandou parar.
  def block_run(run, code = 'nao_autorizado')
    run.finish!('blocked', failure_code: code)
  end

  # Execução antiga, sem `agent_inbox_id`, aceita qualquer vínculo autorizado (mesma regra do mesmo_vinculo?).
  def dono_mudou?(run, vinculo)
    run.agent_inbox_id.present? && vinculo.id != run.agent_inbox_id
  end

  def retry_or_fail(run, native, attempt)
    run.record_attempt!
    return fail_run(run, native, 'tool_failed') if run.expired? || attempt + 1 >= AsyncConfig::MAX_ATTEMPTS

    reschedule(run, attempt)
  end

  # A passada seguinte, no intervalo desta tentativa; com `curto`, no primeiro intervalo da progressão do
  # agente (a ferramenta pediu a consulta logo: `Progress#confirmar_logo?`). A tentativa conta igual.
  def reschedule(run, attempt, curto: false)
    self.class.set(wait: AsyncConfig.interval_for(run.agent, curto ? 0 : attempt))
        .perform_later(run.id, attempt + 1)
  end

  # A publicação é ADIADA enquanto a entrega humanizada do turno ainda está em curso —
  # publicar no meio dela entregaria o arquivo antes da frase que o promete. O job adiado carrega a forma que o
  # publicador devolve em `adiada`: o arquivo já gravado (`ArquivoGravado`), sem a URL do portal.
  def publish(run, entrega)
    result = ::Autonomia::Agents::Tools::AsyncPublisher.new(run: run).publish(entrega)
    if result.deferred?
      ::Autonomia::Agents::Tools::AsyncPublishJob
        .set(wait: AsyncConfig::PUBLISH_DEFER_SECONDS.seconds)
        .perform_later(run.id, result.adiada || entrega, 1)
    end
    result
  end

  # "Já submeti?" é a NOSSA marca, não o conteúdo do handle. Sem ela, uma ferramenta que devolvesse
  # nil ou {} no `start` faria a passada seguinte submeter de novo — até 60 vezes, cada uma uma
  # cotação real no portal, que é exatamente o custo que este job existe para evitar.
  def submitted?(run)
    run.handle.is_a?(Hash) && run.handle[SUBMITTED_KEY].present?
  end

  # As marcas NOSSAS no handle: submetido, intenções, possivelmente duplicada, encerrado, e a lista
  # do aceite. A ferramenta não as vê (`tool_handle`) e não as escreve PELO HANDLE
  # (`parte_da_ferramenta` as tira do que ela devolve — o que ela alcança por outro caminho está na
  # nota do fim); elas só mudam por escritas mescladas no banco (`ToolRun#merge_handle!`,
  # `#record_attempt!`, `#registrar_entrega_aceita!`), nunca por cópia da memória.
  #
  # A LISTA DO ACEITE PRECISA ESTAR AQUI, e não é detalhe: ela é escrita NO MEIO da passada, e o
  # handle que a ferramenta devolve foi lido ANTES. Se ela viajasse no handle da ferramenta, o
  # `record_attempt!` do fim da passada a regravaria com a cópia velha — o token recém-aceito
  # sumiria. A ferramenta a lê pela LINHA (`Tools::EntregaAceita.aceita?`), nunca pelo handle.
  # É EXATAMENTE O QUE ACONTECE com a lista de identidades da ferramenta, que não é marca e por
  # isso É regravada (medido na rodada 6; issue R19 (#418)).
  #
  # A LISTA É A FRONTEIRA DE UM CAMINHO, NÃO DA FERRAMENTA: `ToolRun` recusa
  # `registrar_identidade_emitida!` em qualquer chave desta lista. Isso barra a chave reservada
  # NAQUELE método, e só. A ferramenta recebe a linha inteira, e por ela ainda alcança
  # `merge_handle!` (que grava `autonomia_closed` e cala o encerramento seguinte) e
  # `registrar_entrega_aceita!` (que forja um aceite) — medido na rodada 7, e a fachada estreita que
  # fecharia isso é a issue #419, pré-requisito da 8b.
  #
  # OS SLOTS DOS EVENTOS (PR C, `Tools::Evento`) também: quem os adquire é o motor, e a ferramenta nunca os vê.
  MARCAS = [SUBMITTED_KEY, CLOSED_KEY, ToolRun::INTENCOES, ToolRun::POSSIVELMENTE_DUPLICADA, ToolRun::PEDIDO,
            ToolRun::ENCERRADA_EM, ToolRun::ENTREGAS_ACEITAS, ::Autonomia::Agents::Tools::Evento::COMECO_KEY,
            ::Autonomia::Agents::Tools::Evento::FECHO_KEY, ::Autonomia::Agents::Tools::Encerramento::ENTREGA_TARDIA_KEY].freeze
  MARCAS_DE_INTENCAO = [ToolRun::INTENCOES, ToolRun::POSSIVELMENTE_DUPLICADA].freeze

  # O handle da FERRAMENTA, sem as nossas marcas: ela não precisa conhecer o nosso controle — nem
  # na consulta, nem no fechamento.
  def tool_handle(run)
    run.handle.to_h.except(*MARCAS)
  end

  # O que vai ao banco depois do `start`: a parte da ferramenta mais "submetido", MESCLADA por cima
  # do que está lá. As marcas da linha ficam onde estão; uma marca que a ferramenta tenha inventado
  # não entra.
  def submitted_handle(handle)
    parte_da_ferramenta(handle).merge(SUBMITTED_KEY => true)
  end

  # A consulta só atualiza o handle quando a ferramenta devolve um novo.
  def merged_handle(handle)
    return nil unless handle.is_a?(Hash) && handle.present?

    submitted_handle(handle)
  end

  def parte_da_ferramenta(handle)
    (handle.is_a?(Hash) ? handle : {}).except(*MARCAS)
  end
end
