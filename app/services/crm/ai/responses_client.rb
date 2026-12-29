require 'ipaddr'
require 'resolv'

module Crm
  module Ai
    class ResponsesClient
      include LacoComLeitura
      include AoVivo

      # `status`: o HTTP da resposta, quando houve resposta. `passageira?`: a falha que pode passar sozinha, depois das
      # novas tentativas daqui (rede, tempo esgotado, 408, 429 e 5xx); quem chama decide se tenta de novo mais tarde
      # (o leitor de mídia do CRM, #2109). Sem `status:` nem `rede:`, como antes: não é passageira. `tempo_esgotado?`: o
      # pedido chegou e a resposta não voltou a tempo (Net::ReadTimeout): a OpenAI pode ter processado e cobrado (#2301).
      # `incomplete_reason`: a OpenAI parou a resposta no meio (status incomplete; por exemplo, max_output_tokens) e não
      # sobrou texto. Vem só o motivo que ela manda, nunca o texto (#2696).
      # `code`: o código do erro que a OpenAI manda no JSON (`error.code`, ou `error.type` sem ele); `error_type`: o
      # `error.type`. `sem_credito?`: a chave ficou sem crédito; o Construtor usa para dizer isso ao dono da chave (#3202).
      # A OpenAI manda, para a mesma falta de crédito, `code: credit_balance_exhausted` com `type: insufficient_quota`
      # (visto no log de produção em 24/11) ou `code: insufficient_quota`: vale qualquer um dos dois campos.
      class Error < StandardError
        SEM_CREDITO = %w[insufficient_quota credit_balance_exhausted].freeze

        attr_reader :status, :incomplete_reason, :code, :error_type

        def initialize(message = nil, status: nil, rede: false, tempo_esgotado: false, incomplete_reason: nil, code: nil,
                       error_type: nil)
          super(message)
          @status = status
          @code = code
          @error_type = error_type
          @rede = rede
          @tempo_esgotado = tempo_esgotado
          @incomplete_reason = incomplete_reason
        end

        def passageira?
          @rede || [408, 429].include?(@status.to_i) || @status.to_i >= 500
        end

        def tempo_esgotado? = @tempo_esgotado

        def sem_credito? = SEM_CREDITO.include?(@code) || SEM_CREDITO.include?(@error_type)
      end

      REQUEST_TIMEOUT = 180
      MAX_RETRIES = 2
      RETRYABLE_STATUS_CODES = [408, 429, 500, 502, 503, 504].freeze
      # A tentativa HTTP passou do `timeout:` inteiro, somando as fases (#2579). Ver `tentativa`.
      class AttemptTimeout < StandardError; end
      NETWORK_ERRORS = [Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout, AttemptTimeout, EOFError,
                        Errno::ECONNRESET, Errno::ECONNREFUSED, Errno::ETIMEDOUT, SocketError].freeze

      # Teto duro de rodadas COM ferramenta, acima do que qualquer chamador pede.
      # Trinta: o Guia da Plataforma arruma uma conta inteira num pedido (#4082).
      # Os demais pedem seis ou menos, e nada muda para eles.
      MAX_RODADAS_DE_FERRAMENTA = 30

      # Orçamento de TEMPO do laço, e ele não é redundante com o de rodadas: os
      # dois protegem coisas diferentes. O teto de rodadas impede laço infinito;
      # este impede que um modelo lento segure uma thread do Sidekiq por minutos.
      #
      # 180 segundos, por decisão do Rodrigo em 21/09/2026. Só é seguro porque os
      # chamadores com mais de uma rodada — o Guia (#572) e o especialista de
      # cotação (#585, seis rodadas e orçamento próprio) — rodam num job. Na
      # requisição, o `rack-timeout` de produção mata tudo aos 15s, e este número
      # não teria efeito nenhum além de trocar resposta por erro 500. Os demais
      # agentes usam UMA rodada, e para eles este teto nunca chega a ser checado.
      #
      # Ele impede que uma rodada NOVA comece; a que já começou termina — e a
      # ida final vai sempre sem ferramenta, então o laço termina de qualquer jeito.
      # É o PADRÃO: quem roda num job e precisa de mais passa `max_segundos:` (o
      # especialista de cotação, chat#585, que não pode ter rodada cortada pelo relógio).
      MAX_SEGUNDOS_DE_FERRAMENTA = 180

      # Modelos que põem o `instructions` do topo DEPOIS do `input` (#3582). Neles a instrução fica fora do cache de
      # prompt e é cobrada cheia em toda chamada; como 1ª mensagem `developer` do input, a mesma instrução entra no cache
      # (guia de prompt caching da OpenAI, "How prefix matching works"). Provado na chamada real em 10/12/2026, com a
      # instrução da Universal: 0 tokens lidos do cache com `instructions`, 18.169 de 18.172 como `developer`.
      INSTRUCOES_COMO_DEVELOPER = %w[gpt-6.2-sol].freeze

      # feature/account/pipeline são OPCIONAIS e só servem à telemetria de consumo (Gestão IA):
      # quando ambos feature+account estão presentes, cada chamada bem-sucedida grava 1 evento de uso
      # (só metadados — nunca prompt/resposta). Sem eles, comportamento idêntico ao anterior.
      # cache_key_scope controla SÓ a etiqueta de roteamento de cache (prompt_cache_key), não a
      # telemetria nem o conteúdo. :account (padrão) isola por conta (multi-tenant). :feature usa só a
      # feature — válido quando o prefixo (instructions) é conta-agnóstico (ex.: classify), consolidando
      # o roteamento entre contas p/ subir o hit-rate global do mesmo prefixo.
      # `max_retries: 0` é para quem chama dentro da requisição web, com prazo (o teste do Decisor, #858):
      # cada nova tentativa usa o `timeout` inteiro de novo, mais a espera, e passaria do teto de 15 s.
      # `cache_key:` (#1367) é para quem mede com um rótulo diferente da chave de cache (o Construtor, com uma
      # feature por fase e uma chave só por conta). Ausente, a chave é exatamente a de antes.
      # `log_so_tipo_e_status: true` (#2899, decisão D5) é para quem manda dado de cliente que a mensagem de erro pode
      # ecoar (o leitor de apólice em PDF): o registro de falha leva o tipo, o código e o status do erro, nunca a
      # mensagem. Desligado, o padrão, o registro é exatamente o de antes.
      def initialize(credential:, feature: nil, account: nil, pipeline: nil, cache_key_scope: :account, max_retries: MAX_RETRIES,
                     cache_key: nil, log_so_tipo_e_status: false)
        @credential = credential
        @log_so_tipo_e_status = log_so_tipo_e_status
        @max_retries = max_retries
        @feature = feature
        @account = account
        @pipeline = pipeline
        @cache_key_scope = cache_key_scope
        @cache_key = cache_key
      end

      # `tool_choice:` (#1367) desliga as ferramentas de UMA chamada ('none') sem tirá-las da lista: a lista faz parte
      # do prefixo em cache, e mudá-la faria a chamada seguinte, com as ferramentas, perder o cache. Ausente, o corpo
      # é exatamente o de antes. `max_output_tokens:` (#2696) é o teto de saída da chamada (raciocínio incluído); nil,
      # o padrão, não vai no corpo. `timeout:` é o teto de cada tentativa HTTP, somando as fases (#2579, ver `tentativa`).
      # `total_timeout:` (#2696) é o prazo da chamada inteira, novas tentativas e esperas incluídas, em segundos; nil, o
      # padrão, não muda nada. Ver `with_total_timeout`.
      def create(model:, instructions:, input:, schema: nil, reasoning_effort: 'low', tools: nil, timeout: REQUEST_TIMEOUT,
                 tool_choice: nil, max_output_tokens: nil, total_timeout: nil)
        body = base_body(model, instructions, input, schema, reasoning_effort, tools).merge(store: false)
        body[:tool_choice] = tool_choice if tool_choice.present? && tools.present?
        body[:max_output_tokens] = max_output_tokens if max_output_tokens.present?
        started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        response = with_total_timeout(total_timeout, model: model, started_at: started_at) do
          post_responses(body, timeout: timeout, operation: 'responses.create', started_at: started_at)
        end
        parse_response(response, model: model, requested_tools: tools, started_at: started_at, reasoning_effort: reasoning_effort)
      end

      # O laço de ferramentas dos agentes Autonom.ia. O modelo pede uma ou mais
      # `function_call`, quem chamou executa do nosso lado e devolve saídas curtas.
      #
      # `max_rodadas` é quantas idas ao modelo podem SAIR COM FERRAMENTA. Uma — o
      # padrão — é o comportamento histórico: chama, executa, e a última ida vai
      # sem ferramenta, então o modelo é obrigado a responder com o que tem.
      #
      # Acima de uma, ele pode olhar o que a ferramenta devolveu e chamar de
      # novo: outra página, outros campos, outro recurso. É o que o Guia da
      # Plataforma precisa (#568) e o que a esteira anterior não conseguia fazer.
      # A última rodada SEMPRE vai sem ferramenta — é isso que garante que o laço
      # termina, mesmo com um modelo que insista em chamar.
      #
      # `leitura:` (#3225) é a leitura da mensagem que o cliente manda no meio do turno (`Operate::LeituraNoTurno`): com
      # ela, o laço é o do `LacoComLeitura`. Sem ela (o padrão), o laço é o de sempre (`laco_de_ferramentas`).
      #
      # `ouvinte:` (#4083) recebe a resposta enquanto o modelo escreve (`AoVivo`). Sem ele, a ida é a de sempre.
      #
      # `no_limite:` (#4082) é o que o modelo lê quando as rodadas ou o tempo acabam com ele ainda querendo chamar: sem isto
      # ele não sabe por que ficou sem ferramenta. Ausente, a última ida é a de sempre.
      #
      # `primeira_ferramenta:` (#4148) é o nome da função que o modelo chama na primeira ida; nas outras ele escolhe. Sem ela, o
      # corpo é o de sempre.
      def create_with_tool_executor(leitura: nil, **, &)
        return laco_com_leitura(novo_laco(leitura: leitura, **), &) if leitura

        laco_de_ferramentas(**, &)
      end

      # Background mode: a OpenAI aceita o pedido e processa do lado dela; retorna na hora um
      # response_id que buscamos depois com retrieve. EXIGE store:true (a resposta fica retida
      # p/ ser recuperada). Usado pela geração de e-mail (operação de vários minutos).
      # Aqui e no retrieve NÃO se grava consumo, de propósito: quem grava é o PollJob do e-mail, uma vez,
      # quando o pedido chega a completed.
      def create_background(model:, instructions:, input:, schema: nil, reasoning_effort: 'low', tools: nil)
        body = base_body(model, instructions, input, schema, reasoning_effort, tools).merge(store: true, background: true)
        started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        response = post_responses(body, timeout: REQUEST_TIMEOUT, operation: 'responses.create_background', started_at: started_at)
        payload = parse_raw(response, operation: 'responses.create_background', model: model, started_at: started_at)
        { id: payload['id'], status: payload['status'] }
      end

      # Consulta o estado de um pedido em background. status ∈ queued/in_progress/completed/
      # failed/incomplete/cancelled. Quando completed devolve o texto; senão devolve o erro.
      def retrieve(response_id)
        started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        response = with_timeout_guard(operation: 'responses.retrieve', response_id: response_id, started_at: started_at) do
          tentativa(:get, "/v1/responses/#{response_id}", timeout: REQUEST_TIMEOUT)
        end
        payload = parse_raw(response, operation: 'responses.retrieve', response_id: response_id, started_at: started_at)
        {
          status: payload['status'],
          model: payload.fetch('model'),
          text: payload['output_text'].presence || extract_output_text(payload),
          usage: payload['usage'] || {},
          buscas: buscas_na_web(payload),
          error: payload.dig('error', 'message') || payload.dig('incomplete_details', 'reason')
        }
      end

      # Best-effort: apaga a resposta retida na OpenAI após persistirmos (minimiza retenção).
      def delete(response_id)
        started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        with_timeout_guard(operation: 'responses.delete', response_id: response_id, started_at: started_at) do
          tentativa(:delete, "/v1/responses/#{response_id}", timeout: REQUEST_TIMEOUT)
        end
        true
      rescue Error => e
        log_exception('responses.delete', e, response_id: response_id, started_at: started_at)
        false
      end

      private

      # O laço de sempre (sem a leitura do meio do turno).
      def laco_de_ferramentas(model:, instructions:, input:, schema:, reasoning_effort: 'low', tools: nil,
                              timeout: REQUEST_TIMEOUT, max_rodadas: 1, max_segundos: MAX_SEGUNDOS_DE_FERRAMENTA, ouvinte: nil,
                              primeira_ferramenta: nil, no_limite: nil)
        unless block_given? && tools.present?
          return create(model: model, instructions: instructions, input: input, schema: schema,
                        reasoning_effort: reasoning_effort, tools: tools, timeout: timeout)
        end

        conversa = normalize_input(input)
        usadas = []
        comeco = Process.clock_gettime(Process::CLOCK_MONOTONIC)

        max_rodadas.to_i.clamp(1, MAX_RODADAS_DE_FERRAMENTA).times do |vez|
          break if tempo_esgotado?(comeco, max_segundos)

          payload, started_at = rodada(model, instructions, conversa, schema, reasoning_effort, tools, timeout, ouvinte,
                                       (primeira_ferramenta if vez.zero?))
          usadas |= tools_used(payload)
          registrar_rodada(payload, model, tools, usadas, reasoning_effort, started_at)

          calls = function_calls(payload)
          return respondido(payload, model, tools, started_at, reasoning_effort, usadas) if calls.empty?

          conversa += Array(payload['output']) + Array(yield(calls))
        end

        # Acabaram as rodadas (ou o tempo) e ele ainda queria chamar. A última
        # ida vai SEM ferramenta: ou ele responde com o que já leu, ou diz que
        # não conseguiu — nunca fica girando.
        conversa += [{ role: 'developer', content: [{ type: 'input_text', text: no_limite }] }] if no_limite
        fechamento(model, instructions, conversa, schema, reasoning_effort, tools, timeout, usadas, ouvinte)
      end

      # O laço já gastou o orçamento de tempo? Medido em relógio monotônico, que
      # não anda para trás com ajuste de hora do sistema.
      def tempo_esgotado?(comeco, max_segundos)
        (Process.clock_gettime(Process::CLOCK_MONOTONIC) - comeco) > max_segundos
      end

      # UMA ida ao modelo com as ferramentas na mesa. -> [payload, started_at].
      def rodada(model, instructions, conversa, schema, reasoning_effort, tools, timeout, ouvinte = nil, ferramenta = nil)
        started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        body = base_body(model, instructions, conversa, schema, reasoning_effort, tools).merge(store: false, **escolha_de(ferramenta))
        response = ida(body, ouvinte: ouvinte, timeout: timeout, operation: 'responses.create', started_at: started_at)
        [parse_raw(response, operation: 'responses.create', model: model, started_at: started_at), started_at]
      end

      def registrar_rodada(payload, model, tools, usadas, reasoning_effort, started_at)
        log_call(model, tools, usadas, started_at)
        record_usage(payload, model, reasoning_effort, started_at)
      end

      def escolha_de(ferramenta) = ferramenta ? { tool_choice: { type: 'function', name: ferramenta } } : {}

      # O modelo parou de pedir ferramenta e respondeu: é esta a resposta. O consumo desta ida o laço já gravou
      # (#1656): gravar de novo aqui dobrava a rodada final no Gasto com IA.
      def respondido(payload, model, tools, started_at, reasoning_effort, usadas)
        resultado = parse_response_payload(payload, model: model, requested_tools: tools, started_at: started_at,
                                                    reasoning_effort: reasoning_effort, registrar_uso: false)
        resultado[:tools_used] = (Array(resultado[:tools_used]) + usadas).uniq
        resultado
      end

      # A ida final, sem ferramenta no corpo: o modelo responde com o que já tem.
      def fechamento(model, instructions, conversa, schema, reasoning_effort, tools, timeout, usadas, ouvinte = nil)
        started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        body = base_body(model, instructions, conversa, schema, reasoning_effort, nil).merge(store: false)
        response = ida(body, ouvinte: ouvinte, timeout: timeout, operation: 'responses.create.tool_result',
                             started_at: started_at)
        resultado = parse_response(response, model: model, requested_tools: tools,
                                             started_at: started_at, reasoning_effort: reasoning_effort)
        resultado[:tools_used] = (Array(resultado[:tools_used]) + usadas).uniq
        resultado
      end

      def base_body(model, instructions, input, schema, reasoning_effort, tools = nil)
        body = {
          model: model,
          instructions: instructions,
          input: normalize_input(input),
          reasoning: { effort: reasoning_effort }
        }
        instrucoes_como_developer!(body) if INSTRUCOES_COMO_DEVELOPER.include?(model)
        key = prompt_cache_key
        body[:prompt_cache_key] = key if key.present?
        body[:text] = structured_text_format(schema) if schema.present?
        body[:tools] = tools if tools.present?
        body
      end

      # Ver INSTRUCOES_COMO_DEVELOPER. A instrução vira a 1ª mensagem do input, antes de tudo, e o corpo deixa de levar
      # `instructions`: o resto do pedido (modelo, raciocínio, formato, ferramentas) fica igual.
      def instrucoes_como_developer!(body)
        instrucoes = body.delete(:instructions)
        return if instrucoes.blank?

        body[:input] = [{ role: 'developer', content: [{ type: 'input_text', text: instrucoes }] }] + body[:input]
      end

      # Etiqueta de roteamento de cache da OpenAI: pedidos com a mesma chave tendem ao mesmo backend,
      # elevando o hit-rate do prefixo estável (a instrução; no gpt-6.2-sol, a 1ª mensagem developer, ver
      # INSTRUCOES_COMO_DEVELOPER). Derivada de feature:account — isola por
      # conta (multi-tenant) p/ uma conta de alto volume não degradar o roteamento das outras. Só
      # metadado de roteamento — NUNCA contém conteúdo/credencial. Ausente quando não há feature
      # (caching automático ≥1024 tok segue valendo, só sem o ganho de roteamento).
      def prompt_cache_key
        return @cache_key.to_s if @cache_key.present?
        return if @feature.blank?
        return @feature.to_s if @cache_key_scope == :feature

        @account.present? ? "#{@feature}:#{@account.id}" : @feature.to_s
      end

      def auth_headers
        { 'Authorization' => "Bearer #{@credential[:api_key]}", 'Content-Type' => 'application/json' }
      end

      def post_responses(body, timeout:, operation:, started_at:)
        with_timeout_guard(operation: operation, model: body[:model], started_at: started_at) do
          tentativa(:post, '/v1/responses', timeout: timeout, body: body.to_json)
        end
      rescue Error => e
        log_exception(operation, e, model: body[:model], started_at: started_at) unless e.message.start_with?('network_timeout:')
        raise
      end

      # Uma tentativa HTTP. O `timeout:` do HTTParty vale por fase (abrir, escrever, ler), não para o pedido: com 12, uma
      # abertura lenta seguida de uma leitura lenta passa de 24 s e do corte de 15 s do Rack::Timeout (#2579). O relógio
      # de parede em volta faz do mesmo número o teto da tentativa inteira, e quem chama continua passando um número só.
      # Classe própria pelo mesmo motivo do TotalTimeout. Estourou, é erro de rede como os outros prazos: entra nas novas
      # tentativas e sai como tempo esgotado (o pedido pode ter chegado e sido cobrado). Só a ida HTTP fica dentro, e
      # a URL é montada aqui dentro: o `api_base` consulta o DNS (ApiBaseGuard, Resolv em Ruby puro, que com um servidor
      # de nomes lento leva dezenas de segundos), e essa consulta também conta no prazo.
      def tentativa(metodo, caminho, timeout:, **opcoes)
        Timeout.timeout(timeout, AttemptTimeout) do
          HTTParty.public_send(metodo, "#{api_base}#{caminho}", headers: auth_headers, timeout: timeout, max_retries: 0, **opcoes)
        end
      end

      # O prazo total envolve SÓ a ida HTTP, nunca o registro de uso nem outra escrita no banco (o mesmo padrão do
      # Autonomia::Prospecting::SafePageFetcher#fetch). A classe do estouro é própria: o Net::HTTP pega Timeout::Error e
      # Net::ReadTimeout lá dentro. Estourou, sai o mesmo erro de prazo da rede (`network_timeout:`, tempo esgotado).
      class TotalTimeout < StandardError; end

      def with_total_timeout(seconds, model:, started_at:, &)
        return yield if seconds.nil?

        Timeout.timeout(seconds, TotalTimeout, &)
      rescue TotalTimeout
        log_failure('responses.create', model: model, error_type: 'total_timeout', started_at: started_at)
        raise Error.new('network_timeout: total_timeout', rede: true, tempo_esgotado: true)
      end

      # Até duas novas tentativas só do HTTP; nunca repete o executor de ferramentas.
      # Erros permanentes (400/401/403/404/422) seguem direto ao tratamento existente. A 429 de chave sem crédito
      # também (#3202): ela não passa sozinha em segundos, e repetir só atrasava a resposta à pessoa.
      # Timeout e erro HTTP (aqui e no parse_raw) não gravam consumo: sem `usage` no payload não há
      # número a gravar, e não se inventa um (#1656).
      def with_timeout_guard(operation: nil, model: nil, response_id: nil, started_at: nil)
        retries = 0
        loop do
          begin
            response = yield
            return response unless repetir?(response, retries)
          rescue *NETWORK_ERRORS => e
            if retries >= @max_retries
              log_exception(operation || 'openai.request', e, model: model, response_id: response_id, started_at: started_at)
              tempo_esgotado = e.is_a?(Net::ReadTimeout) || e.is_a?(AttemptTimeout)
              raise Error.new("network_timeout: #{e.class.name.demodulize.underscore}", rede: true, tempo_esgotado: tempo_esgotado)
            end
          end

          retries += 1
          sleep(retries)
        end
      end

      def repetir?(response, retries)
        RETRYABLE_STATUS_CODES.include?(response.code.to_i) && retries < @max_retries && !sem_credito_na_resposta?(response)
      end

      def sem_credito_na_resposta?(response)
        Error.new(code: extract_error_code(response), error_type: extract_error_type(response)).sem_credito?
      end

      def parse_raw(response, operation: 'openai.request', model: nil, response_id: nil, started_at: nil)
        unless response.success?
          log_http_error(response, operation: operation, model: model, response_id: response_id, started_at: started_at)
          raise Error.new(extract_error_message(response), status: response.code.to_i, code: extract_error_code(response),
                                                           error_type: extract_error_type(response))
        end

        response.parsed_response
      end

      # Back-compat: String callers (followup/summary/classify/rewrite) keep working — a plain
      # string is wrapped as a single user text part. Arrays (multimodal content parts / messages)
      # are passed through untouched.
      def normalize_input(input)
        return input unless input.is_a?(String)

        [{ role: 'user', content: [{ type: 'input_text', text: input }] }]
      end

      def api_base
        base = base_configurada
        validate_api_base!(base)
        base
      end

      # O endereço como veio na credencial, sem a conferência do ApiBaseGuard (que consulta o DNS).
      def base_configurada = (@credential[:api_base].presence || 'https://api.openai.com').to_s.strip.chomp('/')

      # Delega ao guard SSRF compartilhado (fonte única; usado também pelo EmbeddingService).
      # Preserva o contrato externo: levanta Crm::Ai::ResponsesClient::Error 'invalid_api_base'.
      def validate_api_base!(base)
        ::Crm::Ai::ApiBaseGuard.validate!(base)
      rescue ::Crm::Ai::ApiBaseGuard::BlockedError
        raise Error, 'invalid_api_base'
      end

      def structured_text_format(schema)
        {
          format: {
            type: 'json_schema',
            name: schema[:name] || 'crm_ai_response',
            strict: true,
            schema: schema[:schema]
          }
        }
      end

      def parse_response(response, model: nil, requested_tools: nil, started_at: nil, reasoning_effort: nil)
        unless response.success?
          log_http_error(response, operation: 'responses.create', model: model, started_at: started_at)
          raise Error.new(extract_error_message(response), status: response.code.to_i, code: extract_error_code(response),
                                                           error_type: extract_error_type(response))
        end

        parse_response_payload(response.parsed_response, model: model, requested_tools: requested_tools,
                                                         started_at: started_at, reasoning_effort: reasoning_effort)
      end

      def parse_response_payload(payload, model: nil, requested_tools: nil, started_at: nil, reasoning_effort: nil,
                                 registrar_uso: true)
        # Grava ANTES de checar o texto: a ida que volta vazia também foi cobrada (#1656).
        record_usage(payload, model, reasoning_effort, started_at) if registrar_uso
        text = payload['output_text'].presence || extract_output_text(payload)
        incomplete = incomplete_reason(payload)
        if text.blank?
          log_failure(
            'responses.create',
            model: model,
            response_id: payload['id'],
            error_code: 'empty_response',
            error_type: incomplete && "incomplete_#{incomplete}",
            error_message: 'empty_response',
            started_at: started_at
          )
          raise Error.new('empty_response', incomplete_reason: incomplete)
        end

        used = tools_used(payload)
        log_call(model, requested_tools, used, started_at)
        result = {
          text: text,
          usage: payload['usage'] || {},
          response_id: payload['id'],
          tools_used: used
        }
        # Só quando a resposta veio cortada (#2696): o texto pode ser um pedaço. Sem corte, o hash é o de antes.
        incomplete ? result.merge(incomplete_reason: incomplete) : result
      end

      def incomplete_reason(payload)
        return unless payload['status'] == 'incomplete'

        payload.dig('incomplete_details', 'reason').presence || 'unknown'
      end

      def function_calls(payload)
        Array(payload['output']).select { |item| item['type'] == 'function_call' }
      end

      # Telemetria de consumo (Gestão IA). Só dispara quando o cliente foi construído com
      # feature+account; o próprio UsageRecorder é best-effort e nunca levanta.
      # `feature:` (#3225): a etiqueta desta ida, quando não é a do cliente (as voltas da leitura no meio do turno).
      def record_usage(payload, model, reasoning_effort, started_at, feature: @feature)
        return if @feature.blank? || @account.blank?

        latency = started_at ? ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000).round : nil
        UsageRecorder.record(
          account: @account, feature: feature, model: model, usage: payload['usage'],
          reasoning_effort: reasoning_effort, latency_ms: latency, pipeline: @pipeline,
          chave: @credential[:source], buscas: buscas_na_web(payload)
        )
      end

      # Só a ação `search` tem tarifa: abrir uma página achada e procurar dentro dela não.
      def buscas_na_web(payload)
        Array(payload['output']).count { |item| item['type'] == 'web_search_call' && item.dig('action', 'type') == 'search' }
      end

      # Tipos de item de output que representam uso de ferramenta (sufixo _call). SÓ metadados —
      # nunca conteúdo/args. Ex.: web_search_call → web_search, file_search_call → file_search.
      def tools_used(payload)
        Array(payload['output']).filter_map do |item|
          type = item['type'].to_s
          type.delete_suffix('_call') if type.end_with?('_call')
        end.uniq
      end

      # 1 log por chamada: modelo, tools pedidas, tools usadas, latência. NUNCA prompt/conteúdo/
      # credencial (só metadados — auditoria de uso de web_search etc.).
      def log_call(model, requested_tools, used, started_at)
        latency = started_at ? ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000).round : nil
        requested = Array(requested_tools).filter_map { |t| t.is_a?(Hash) ? (t[:type] || t['type']) : t }
        Rails.logger.info(
          "[crm][ai][responses] model=#{model} tools_requested=#{requested.join(',')} " \
          "tools_used=#{used.join(',')} latency_ms=#{latency}"
        )
      end

      def log_http_error(response, operation:, model: nil, response_id: nil, started_at: nil)
        parsed = safe_parsed_response(response)
        error = parsed.is_a?(Hash) ? parsed['error'] : nil
        log_failure(
          operation,
          model: model,
          response_id: response_id,
          status: response.code,
          request_id: response.headers['x-request-id'] || response.headers['openai-request-id'],
          error_code: error.is_a?(Hash) ? error['code'] : nil,
          error_type: error.is_a?(Hash) ? error['type'] : nil,
          error_message: http_error_message(response),
          started_at: started_at
        )
      end

      # No 4xx a mensagem da OpenAI pode ecoar o input (o texto do cliente): o log fica com error_code e error_type.
      # No 5xx a mensagem é do lado deles e continua no log.
      def http_error_message(response)
        response.code.to_i.between?(400, 499) ? nil : extract_error_message(response)
      end

      def log_exception(operation, exception, model: nil, response_id: nil, started_at: nil)
        log_failure(
          operation,
          model: model,
          response_id: response_id,
          error_type: exception.class.name,
          error_message: exception.message,
          started_at: started_at
        )
      end

      # Loga somente metadados operacionais. Nunca prompt, input, output, headers de auth
      # nem corpo bruto da resposta, pois podem conter dados do cliente.
      def log_failure(operation, model: nil, response_id: nil, status: nil, request_id: nil,
                      error_code: nil, error_type: nil, error_message: nil, started_at: nil)
        latency = started_at ? ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000).round : nil
        Rails.logger.error(
          "[crm][ai][openai_error] operation=#{operation} model=#{model} status=#{status} " \
          "error_code=#{error_code} error_type=#{error_type} request_id=#{request_id} " \
          "response_id=#{response_id} credential_source=#{@credential[:source]} api_host=#{api_host} " \
          "latency_ms=#{latency} message=#{@log_so_tipo_e_status ? nil : error_message.to_s.truncate(300)}"
        )
      end

      def safe_parsed_response(response)
        response.parsed_response
      rescue StandardError
        nil
      end

      # Só para o log: lê o endereço configurado sem consultar o DNS de novo. Com o `api_base`, o log de uma tentativa
      # que estourou pelo DNS lento repetia a consulta fora do prazo (#2579).
      def api_host
        URI.parse(base_configurada).host
      rescue StandardError
        nil
      end

      # O que o modelo disse enquanto trabalhava (`commentary`) não é a resposta: junto com ela, o JSON não se lê.
      def extract_output_text(payload)
        mensagens = Array(payload['output']).select { |item| item['type'] == 'message' }
        finais = mensagens.reject { |item| item['phase'] == 'commentary' }
        (finais.presence || mensagens).flat_map do |item|
          Array(item['content']).filter_map do |part|
            part['text'] if part['type'] == 'output_text'
          end
        end.join("\n").presence
      end

      def extract_error_message(response)
        parsed = safe_parsed_response(response)
        return parsed['error']['message'] if parsed.is_a?(Hash) && parsed.dig('error', 'message').present?

        "openai_responses_error_#{response.code}"
      end

      def extract_error_code(response)
        parsed = safe_parsed_response(response)
        return unless parsed.is_a?(Hash) && parsed['error'].is_a?(Hash)

        (parsed['error']['code'].presence || parsed['error']['type'].presence)&.to_s
      end

      def extract_error_type(response)
        parsed = safe_parsed_response(response)
        return unless parsed.is_a?(Hash) && parsed['error'].is_a?(Hash)

        parsed['error']['type'].presence&.to_s
      end
    end
  end
end
