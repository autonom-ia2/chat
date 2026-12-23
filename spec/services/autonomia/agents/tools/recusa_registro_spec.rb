require 'rails_helper'

# UM EXEMPLO PARA CADA SAÍDA DE RECUSA (entrega 6, termo 3). As saídas vêm da VARREDURA
# (`VarreduraDeRecusas.saidas`: toda chamada ao registrador e todo `return 'codigo'` do Bound, com o
# método que a contém) e os exemplos são chaveados por SAÍDA — `bound.rb#accept_async#2` —, não por
# motivo. Saída nova sem gatilho aqui reprova; gatilho para saída que não existe mais reprova; motivo
# do catálogo que nenhum gatilho espera reprova.
#
# Cada gatilho percorre o caminho REAL: `Bound#execute`, o `Answerer`, o Runner do especialista, o
# `AsyncRunJob`, e a ferramenta de cotação DE VERDADE (com o conector `mock`, que valida como o
# adapter). Nunca chama o registrador direto — isso é `recusa_spec`.
#
# PROVA POR MUTAÇÃO (10/09/2026): `Rails.logger.debug` no lugar de `info` no registrador derruba
# todos os exemplos; apagar uma entrada da tabela reprova "saída sem gatilho".
RSpec.describe Autonomia::Agents::Tools::Recusa do
  include AkadGarantia
  include JustosCotacaoAuto

  let(:account) do
    create(:account, internal_attributes: { 'autonomia_agents_enabled' => true, 'autonomia_insurance_enabled' => true })
  end
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bot', agent_type: 'custom', status: :active,
                                     enabled: true, instruction: 'Atenda o cliente.', config: { 'with_knowledge' => false })
  end
  let(:agent_inbox) do
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: agent_bot)
  end
  let(:delivery) do
    Autonomia::Agents::Tools::Delivery.new(conversation: conversation, agent_inbox: agent_inbox,
                                           origin_message_id: 77)
  end
  let(:tool) { build_async_tool(start_error: 'start nao roda no turno', poll_error: 'poll nao roda no turno') }
  let(:bound) { Autonomia::Agents::Tools::Bound.new(agent: agent, native: tool) }
  let(:call) { { 'name' => tool.slug, 'arguments' => '{"cpf":"000"}', 'call_id' => 'c1' } }
  let(:cotacao) { Autonomia::Agents::Tools::Native::InsuranceQuote }
  let(:placa) { Autonomia::Agents::Tools::Native::VehicleLookup }
  let(:consulta_de_cep) { Autonomia::Agents::Tools::Native::CepLookup }
  let(:linhas) { [] }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', INSURANCE_QUOTING_ENABLED: 'true') { example.run }
  end

  before do
    enable_test_encryption!
    allow(Rails.logger).to receive(:info).and_call_original
    allow(Rails.logger).to receive(:info).with(a_string_starting_with(described_class::PREFIXO)) { |texto| linhas << texto }
  end

  # O que cada exemplo afirma: a linha saiu UMA vez, com o motivo, e com a conversa e o agente
  # certos. `conversa` é `-` só quando a ausência dela é o próprio motivo (ou a ferramenta síncrona
  # não a conhece). `faltando` aceita Regexp para a ferramenta real, que devolve mais de um campo.
  def padrao(motivo:, **diferencas)
    e = { slug: 'consultar_cotacao', conversa: conversation.id, onde: 'turno', faltando: '-', detalhe: '-' }.merge(diferencas)
    campos = e[:faltando].is_a?(Regexp) ? e[:faltando].source : Regexp.escape(e[:faltando])
    frase = Regexp.escape(described_class::MOTIVOS.fetch(motivo))
    /\A#{Regexp.escape(described_class::PREFIXO)} slug=#{e[:slug]} conversa=#{e[:conversa]} agente=#{agent.id} conta=#{account.id} \
onde=#{e[:onde]} motivo=#{motivo} faltando=#{campos} detalhe=#{Regexp.escape(e[:detalhe])} descricao="#{frase}"\z/
  end

  def falha_da_universal(codigo)
    erro = Autonomia::Seguradoras::Universal::Cliente::Erro.new(codigo)
    Autonomia::Agents::Tools::Native::SeguroViagem::Falhas
      .tratar(erro, acao: 'cotar_seguro_viagem', agent: agent, conversation: conversation)
  end

  def falha_da_justos(codigo)
    erro = Autonomia::Seguradoras::Justos::Cliente::Erro.new(codigo)
    Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto
      .tratar(erro, acao: 'cotar_seguro_auto', agent: agent, conversation: conversation)
  end

  def falha_da_akad(codigo)
    erro = Autonomia::Seguradoras::Akad::Erro.new(codigo)
    Autonomia::Agents::Tools::Native::SeguroGarantia::FalhasDaGarantia
      .tratar(erro, acao: 'cotar_seguro_garantia', agent: agent, conversation: conversation)
  end

  # #3967: uma ferramenta do Seguro Garantia pelo `Bound`, com o acesso à Akad conferido. `respostas` troca a de uma rota da
  # Akad, e `orgao`, o status das fontes do CNPJ de quem pede.
  def garantia_por(ferramenta, argumentos, entrega: delivery, orgao: {}, **respostas)
    acesso_akad(agent)
    nativa = Autonomia::Agents::Tools::Native.const_get(ferramenta)
    with_modified_env(AkadGarantia::AMBIENTE) do
      stub_akad(**respostas)
      stub_orgao(**orgao)
      bound_para(nativa).execute({ 'name' => nativa.slug, 'arguments' => argumentos.to_json }, delivery: entrega)
    end
  end

  def turno_do_cliente_superado
    Autonomia::Agents::Fase2.ligar!(account)
    conversation.update!(additional_attributes: { Autonomia::Agents::Operate::ReplyJob::DEBOUNCE_KEY => { 'pending_message_id' => 78 } })
  end

  def edital_do_cliente
    mensagem = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming)
    anexar_pdf(mensagem, 'Edital de teste', nome: 'edital.pdf')
  end

  def tres_empresas_conferidas
    allow(Autonomia::Agents::Tools::Native::SeguroGarantia::EmpresaDaGarantia).to receive(:demais?).and_return(true)
  end

  def ready_connection
    record = Autonomia::Insurance::Connection.create!(account: account, username: 'c@x.com', password: 'segredo')
    record.update!(status: 'ready')
    record.store_session!({ 'multicalculoToken' => 'multi' }, expires_at: 3.hours.from_now)
    record
  end

  # A busca de atividade do empresarial (chat#641), pelo mesmo caminho das outras ferramentas.
  def buscar_atividade(termos)
    bound_para(Autonomia::Agents::Tools::Native::AtividadeLookup)
      .execute({ 'name' => 'buscar_atividade', 'arguments' => { termos: termos }.to_json }, delivery: delivery)
  end

  def bound_para(native)
    Autonomia::Agents::Tools::Bound.new(agent: agent, native: native)
  end

  # O adapter não responde o schema de auto: a conexão fica sem formulário.
  def adapter_sem_schema
    connector = Autonomia::Insurance::Connector.client
    allow(Autonomia::Insurance::Connector).to receive(:client).and_return(connector)
    allow(connector).to receive(:quote_schema).and_raise(Autonomia::Insurance::Connector::Error.new(:timeout, 'mudo'))
  end

  def bound_com_conferencia(resposta)
    bound_para(build_async_tool(precheck: resposta))
  end

  def bound_sincrono_que(&)
    native = Class.new(Autonomia::Agents::Tools::Native::Base) do
      def self.slug = 'ferramenta_de_teste'
      def self.description = 'teste'
      define_method(:call, &)
    end
    bound_para(native)
  end

  def bound_http_que_falha_com(mensagem)
    record = Autonomia::Agents::Tool.create!(account: account, agent: agent, name: 'Estoque', slug: 'consultar_estoque',
                                             endpoint_url: 'https://exemplo.test/estoque', param_schema: [])
    allow(Autonomia::Agents::Tools::HttpExecutor).to receive(:new)
      .and_raise(Autonomia::Agents::Tools::HttpExecutor::Error, mensagem)
    Autonomia::Agents::Tools::Bound.new(agent: agent, record: record)
  end

  def criar_especialista
    Autonomia::Agents::Specialist.create!(agent: agent, name: 'Auto', slug: 'auto', description: 'cotação de automóvel',
                                          instruction: 'Você cota automóvel.')
  end

  # O modelo é um dublê que devolve a chamada de função pedida e depois uma resposta válida.
  def modelo_que_chama(function_call, resposta)
    resolver = instance_double(Crm::Ai::CredentialResolver, resolve: 'ai-credential')
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(resolver)
    client = instance_double(Crm::Ai::ResponsesClient)
    allow(client).to receive(:create_with_tool_executor) do |**_kwargs, &executor|
      executor&.call(Array.wrap(function_call))
      { text: resposta.to_json }
    end
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(client)
  end

  # O PRINCIPAL (Answerer) recebe uma chamada de função do modelo e a roteia.
  def rodar_principal(function_call)
    modelo_que_chama(function_call, reply: 'ok', confidence: 0.9, should_handoff: false, handoff_reason: nil,
                                    used_snippet_ids: [], answered_from_knowledge: false)
    Autonomia::Agents::Answerer.new(agent: agent, query: 'quero cotar', trust_instruction: true, delivery: delivery).answer
  end

  # #2918: o modelo pede a mesma ferramenta que escreve duas vezes no turno de um agente com as rodadas das prontas.
  def escrever_duas_vezes
    escrita = Autonomia::Agents::Tool.create!(
      account: account, agent: agent, name: 'Registrar pedido', slug: 'registrar_pedido', http_method: 'POST',
      endpoint_url: 'https://erp.exemplo.test/pedidos', param_schema: [{ name: 'numero', type: 'integer', description: 'Número', required: true }]
    )
    sistema_responde('{"status":"registrado"}')
    chamadas = %w[c1 c2].map { |id| { 'name' => escrita.slug, 'call_id' => id, 'arguments' => '{"numero":42}' } }
    modelo_que_chama(chamadas, reply: 'ok', confidence: 0.9, should_handoff: false, handoff_reason: nil, used_snippet_ids: [],
                               answered_from_knowledge: false)
    Autonomia::Agents::Answerer.new(agent: agent, query: 'registra', trust_instruction: true, delivery: delivery,
                                    uma_escrita_por_turno: true).answer
  end

  # O ESPECIALISTA chama uma ferramenta que não tem (foi assim que a Lia ficou muda em 08/09/2026).
  def rodar_especialista_pedindo(nome)
    modelo_que_chama({ 'name' => nome, 'call_id' => 'c1', 'arguments' => '{}' }, resposta: 'ok', dados_faltando: [])
    Autonomia::Agents::Specialists::Runner.new(specialist: criar_especialista, request: 'cotar', delivery: delivery).call
  end

  # O ESPECIALISTA que não chega a trabalhar: sem pedido, sem credencial, modelo fora do formato,
  # exceção, ou resposta vazia.
  def rodar_especialista(request: 'cotar', credencial: 'ai-credential', texto: nil, erro: nil)
    resolver = instance_double(Crm::Ai::CredentialResolver, resolve: credencial)
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(resolver)
    client = instance_double(Crm::Ai::ResponsesClient)
    if erro
      allow(client).to receive(:create_with_tool_executor).and_raise(erro)
    else
      allow(client).to receive(:create_with_tool_executor).and_return({ text: texto })
    end
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(client)
    Autonomia::Agents::Specialists::Runner.new(specialist: criar_especialista, request: request, delivery: delivery).call
  end

  def run_promovida(ferramenta, arguments: { 'placa' => 'ABC1D23' })
    run = Autonomia::Agents::ToolRun.open!(agent: agent, slug: ferramenta.slug, arguments: arguments,
                                           scope: { conversation_id: conversation.id, agent_inbox_id: agent_inbox.id })
    run.promote!(expected_chunks: 0, notify_customer: false, expires_at: 3.minutes.from_now)
    run
  end

  def rodar_job(ferramenta, arguments: { 'placa' => 'ABC1D23' })
    Autonomia::Agents::Tools::AsyncRunJob.new.perform(run_promovida(register_async_tool(ferramenta), arguments: arguments).id, 0)
  end

  # Um gatilho por SAÍDA da varredura. `dispara` roda com `instance_exec` no exemplo; `espera` é o
  # que a linha registrada tem de diferente do padrão.
  def gatilhos # rubocop:disable Metrics/MethodLength, Metrics/AbcSize -- a tabela é o ponto: um gatilho por saída
    {
      'answerer.rb#ler_saida_pronta#1' => {
        espera: { motivo: 'consulta_pronta_indisponivel', slug: 'pronta_cep' },
        dispara: lambda {
          ligar_prontas(account)
          pronta = incluir_pronta('cep', conta: account, agente: agent)
          account.disable_features!(Autonomia::FerramentasProntas::FLAG)
          ligada = Autonomia::Agents::Tools::Bound.new(agent: agent, record: pronta)
          allow(Autonomia::Agents::Tools::Bound).to receive(:for_agent).with(agent).and_return([ligada])
          resposta = rodar_principal({ 'name' => pronta.slug, 'call_id' => 'c1', 'arguments' => '{"cep":"01001000"}' })
          # No atendimento (`trust_instruction`) a consulta que falhou só registra: a resposta ao cliente sai como veio.
          expect(resposta.reply).to eq('ok')
        }
      },
      'bound.rb#execute#1' => {
        espera: { motivo: 'invalid_tool_arguments' },
        dispara: -> { bound.execute(call.merge('arguments' => 'nao-e-json'), delivery: delivery) }
      },
      # As três razões de `async_refusal` saem por esta chamada; cada `return` tem o seu gatilho abaixo. A #2 (o retry
      # do turno, por faixa) tem o gatilho junto das de `async_refusal`, onde morava antes da faixa.
      'bound.rb#accept_async#1' => {
        espera: { motivo: 'async_indisponivel_nesta_superficie', conversa: '-' },
        dispara: -> { bound.execute(call) }
      },
      # O caminho real: a segunda inserção perde para o índice único e `open!` resgata `RecordNotUnique`.
      'bound.rb#abrir_e_registrar#2' => {
        espera: { motivo: 'execucao_ja_em_andamento' },
        dispara: lambda {
          allow(Autonomia::Agents::ToolRun).to receive(:create!).and_raise(ActiveRecord::RecordNotUnique, 'idx_active')
          bound.execute(call, delivery: delivery)
        }
      },
      'bound.rb#accept_async#3' => {
        espera: { motivo: 'tool_execution_error' },
        dispara: lambda {
          allow(Autonomia::Agents::ToolRun).to receive(:open!).and_raise('X-Amz-Signature=abc')
          bound.execute(call, delivery: delivery)
        }
      },
      # O MESMO PEDIDO COM OUTRO NOME NO MESMO TURNO (revisão da chat#615): os dados decidem, não o nome do bem.
      'bound.rb#abrir_e_registrar#1' => {
        espera: { motivo: 'execucao_ja_aberta_neste_turno', slug: 'cotar_seguro' },
        dispara: lambda {
          ready_connection
          dados = { 'cpf' => '04297912678', 'vehicle' => { 'plate' => 'ABC1D23' }, 'cep' => '30130000' }
          ['Nivus', 'VW Nivus'].each_with_index do |nome, i|
            chamada = { 'name' => 'cotar_seguro', 'call_id' => "n#{i}", 'arguments' => dados.merge('item' => nome).to_json }
            bound_para(cotacao).execute(chamada, delivery: delivery)
          end
          expect(delivery.runs.size).to eq(1)
        }
      },
      # "E aí, saiu?" (entrega 10): o mesmo pedido, noutra mensagem, com a consulta ainda rodando.
      'bound.rb#recusar_pela_repeticao#1' => {
        espera: { motivo: 'pedido_repetido', slug: 'cotar_seguro', onde: 'aceite' },
        dispara: lambda {
          ready_connection
          chamada = { 'name' => 'cotar_seguro', 'call_id' => 'c2',
                      'arguments' => '{"item":"Carro","cpf":"04297912678","vehicle":{"plate":"ABC1D23"},"cep":"30130000"}' }
          bound_para(cotacao).execute(chamada, delivery: delivery)
          delivery.runs.last.promote!(expected_chunks: 0, notify_customer: false, expires_at: 3.minutes.from_now)
          outra = Autonomia::Agents::Tools::Delivery.new(conversation: conversation, agent_inbox: agent_inbox,
                                                         origin_message_id: 78)
          bound_para(cotacao).execute(chamada, delivery: outra)
        }
      },
      # A ferramenta que só tem a frase: registra sem saber o que faltou.
      'bound.rb#recusar_pela_conferencia#1' => {
        espera: { motivo: 'conferencia_recusou' },
        dispara: -> { bound_com_conferencia('Ainda preciso do CPF.').execute(call, delivery: delivery) }
      },
      'bound.rb#recusa_http#1' => {
        espera: { motivo: 'tool_http_error', slug: 'consultar_estoque', detalhe: '503' },
        dispara: lambda {
          bound_http_que_falha_com('tool_http_error: 503 Service Unavailable').execute({ 'arguments' => '{}' }, delivery: delivery)
        }
      },
      'bound.rb#run_native#1' => {
        espera: { motivo: 'tool_execution_error', slug: 'ferramenta_de_teste' },
        dispara: -> { bound_sincrono_que { raise 'X-Amz-Signature=abc' }.execute({ 'arguments' => '{}' }, delivery: delivery) }
      },
      'bound.rb#async_refusal#1' => {
        espera: { motivo: 'async_indisponivel_nesta_superficie', conversa: '-' },
        dispara: -> { bound.execute(call, delivery: Autonomia::Agents::Tools::Delivery.new(conversation: nil, agent_inbox: agent_inbox)) }
      },
      'bound.rb#async_refusal#2' => {
        espera: { motivo: 'async_desligado' },
        dispara: -> { with_modified_env(AI_AGENT_ASYNC_TOOLS: 'false') { bound.execute(call, delivery: delivery) } }
      },
      # O TURNO DE UM EVENTO DA COTAÇÃO (PR C) não abre cotação: o especialista chama a ferramenta, e ela recusa.
      'bound.rb#async_refusal#3' => {
        espera: { motivo: 'turno_de_evento' },
        dispara: lambda {
          evento = Autonomia::Agents::Tools::Delivery.new(conversation: conversation, agent_inbox: agent_inbox, evento: 'concluida')
          bound.execute(call, delivery: evento)
          expect(Autonomia::Agents::ToolRun.count).to be_zero
        }
      },
      'bound.rb#accept_async#2' => {
        espera: { motivo: 'execucao_ja_aberta_neste_turno' },
        dispara: lambda {
          bound.execute(call, delivery: delivery)
          delivery.runs.first.promote!(expected_chunks: 0, notify_customer: false, expires_at: 3.minutes.from_now)
          retry_turn = Autonomia::Agents::Tools::Delivery.new(conversation: conversation, agent_inbox: agent_inbox,
                                                              origin_message_id: 77)
          bound.execute(call, delivery: retry_turn)
        }
      },
      'answerer.rb#dispatch_tool_call#1' => {
        # Nome que não existe em catálogo nenhum não vai ao registro: o modelo repete o que o cliente escreve.
        espera: { motivo: 'tool_not_available', slug: 'desconhecida' },
        dispara: -> { rodar_principal('name' => 'ferramenta_que_nao_existe', 'call_id' => 'c1', 'arguments' => '{}') }
      },
      'answerer.rb#run_specialist#1' => {
        espera: { motivo: 'invalid_tool_arguments', slug: 'consultar_auto' },
        dispara: -> { rodar_principal('name' => criar_especialista.function_name, 'call_id' => 'c1', 'arguments' => 'nao-e-json') }
      },
      # Tema 14 (#1434): a ferramenta assíncrona do ajudante não roda; a conversa vai só para o registro.
      'laco_do_ajudante.rb#recusar_assincrona#1' => {
        espera: { motivo: 'ajudante_sem_entrega' },
        dispara: lambda {
          vinculo = vincular(agent, criar_ajudante(account))
          register_async_tool(tool)
          modelo_que_chama({ 'name' => tool.slug, 'call_id' => 'c1', 'arguments' => '{}' }, resposta: 'ok', dados_faltando: [])
          Autonomia::Agents::Specialists::Runner.new(specialist: vinculo, request: 'cotar', delivery: delivery).call
        }
      },
      # Tema 14 (#1434): passado o prazo da resposta, a consulta ao ajudante não roda e o modelo responde com o que tem.
      'ajudantes.rb#recusar_por_limite#1' => {
        espera: { motivo: 'ajudante_limite_atingido', slug: 'consultar_regras_do_produto_auto' },
        dispara: lambda {
          Autonomia::Agents::Fase2.ligar!(account)
          vinculo = vincular(agent, criar_ajudante(account))
          allow(Autonomia::Agents::Ajudantes::Orcamento).to receive(:agora).and_return(0, 10_000)
          rodar_principal('name' => vinculo.function_name, 'call_id' => 'c1', 'arguments' => { pedido: 'x' }.to_json)
        }
      },
      # #2918: com as rodadas das prontas, a ferramenta que escreve roda uma vez por turno; a segunda chamada não roda.
      'uma_escrita_por_turno.rb#recusa_registrada#1' => {
        espera: { motivo: 'acao_ja_feita_neste_turno', slug: 'registrar_pedido' },
        dispara: -> { escrever_duas_vezes }
      },
      'runner.rb#sem_ferramenta#1' => {
        espera: { motivo: 'tool_not_available', slug: 'cotar_seguro' },
        dispara: -> { rodar_especialista_pedindo('cotar_seguro') }
      },
      'runner.rb#call#1' => {
        espera: { motivo: 'especialista_sem_pedido', slug: 'consultar_auto' },
        dispara: -> { rodar_especialista(request: '   ') }
      },
      'runner.rb#call#2' => {
        espera: { motivo: 'especialista_sem_credencial', slug: 'consultar_auto' },
        dispara: -> { rodar_especialista(credencial: nil) }
      },
      'runner.rb#call#3' => {
        espera: { motivo: 'especialista_sem_resposta', slug: 'consultar_auto' },
        dispara: -> { rodar_especialista(texto: 'nao-e-json') }
      },
      'runner.rb#call#4' => {
        espera: { motivo: 'especialista_falhou', slug: 'consultar_auto' },
        dispara: -> { rodar_especialista(erro: RuntimeError.new('X-Amz-Signature=abc')) }
      },
      'runner.rb#format_result#1' => {
        espera: { motivo: 'especialista_nao_concluiu', slug: 'consultar_auto' },
        dispara: -> { rodar_especialista(texto: { resposta: '', dados_faltando: [] }.to_json) }
      },
      # A ferramenta de cotação DE VERDADE: no envio (o job registra) e no turno (o Bound registra).
      'insurance_quote.rb#recusa_do_envio#2' => {
        espera: { motivo: 'json_invalido', slug: 'cotar_seguro', onde: 'envio', faltando: 'dados' },
        dispara: lambda {
          ready_connection
          rodar_job(cotacao, arguments: { 'produto' => 'bike', 'dados' => '{marca: Caloi' })
        }
      },
      # Auto sem formulário (entrega 2): a conexão não tem o schema e o adapter não o dá agora.
      'insurance_quote.rb#recusa_do_envio#3' => {
        espera: { motivo: 'formulario_indisponivel', slug: 'cotar_seguro', onde: 'envio' },
        dispara: lambda {
          ready_connection
          adapter_sem_schema
          rodar_job(cotacao, arguments: { 'produto' => 'auto', 'cpf' => '04297912678' })
        }
      },
      # Sem placa, chassi nem FIPE não há veículo (entrega 2, termo 10): no envio e no turno.
      'insurance_quote.rb#recusa_do_envio#4' => {
        espera: { motivo: 'sem_veiculo', slug: 'cotar_seguro', onde: 'envio', faltando: 'vehicle.plate' },
        dispara: lambda {
          ready_connection
          rodar_job(cotacao, arguments: { 'produto' => 'auto', 'cpf' => '04297912678' })
        }
      },
      'insurance_quote.rb#start#1' => {
        espera: { motivo: 'faltam_dados', slug: 'cotar_seguro', onde: 'envio', faltando: /[a-zA-Z.,]*insured\.document[a-zA-Z.,]*/ },
        dispara: lambda {
          ready_connection
          rodar_job(cotacao, arguments: { 'produto' => 'auto', 'vehicle' => { 'plate' => 'ABC1D23' } })
        }
      },
      # SEM O NOME DO BEM (chat#612): recusa grátis, e nada é aberto.
      'insurance_quote.rb#recusa_de_entrada#1' => {
        espera: { motivo: 'sem_item', slug: 'cotar_seguro', faltando: 'item' },
        dispara: lambda {
          ready_connection
          bound_para(cotacao).execute({ 'name' => 'cotar_seguro', 'arguments' => { produto: 'auto', cpf: '04297912678' }.to_json },
                                      delivery: delivery)
          expect(Autonomia::Agents::ToolRun.count).to be_zero
        }
      },
      'insurance_quote.rb#recusa_de_entrada#2' => {
        espera: { motivo: 'json_invalido', slug: 'cotar_seguro', faltando: 'dados' },
        dispara: lambda {
          ready_connection
          bound_para(cotacao).execute({ 'name' => 'cotar_seguro', 'arguments' => { item: 'Bem', produto: 'bike', dados: '{marca: Caloi' }.to_json },
                                      delivery: delivery)
        }
      },
      # Sem conexão pronta (chat#585): recusa na conferência, e nada é aberto.
      'insurance_quote.rb#recusa_de_entrada#3' => {
        espera: { motivo: 'conexao_indisponivel', slug: 'cotar_seguro' },
        dispara: lambda {
          bound_para(cotacao).execute({ 'name' => 'cotar_seguro', 'arguments' => { item: 'Bem', produto: 'auto', cpf: '04297912678' }.to_json },
                                      delivery: delivery)
          expect(Autonomia::Agents::ToolRun.count).to be_zero
        }
      },
      'insurance_quote.rb#recusa_de_entrada#4' => {
        espera: { motivo: 'formulario_indisponivel', slug: 'cotar_seguro' },
        dispara: lambda {
          ready_connection
          adapter_sem_schema
          bound_para(cotacao).execute({ 'name' => 'cotar_seguro', 'arguments' => { item: 'Bem', produto: 'auto', cpf: '04297912678' }.to_json },
                                      delivery: delivery)
          expect(Autonomia::Agents::ToolRun.count).to be_zero
        }
      },
      'insurance_quote.rb#recusa_de_entrada#5' => {
        espera: { motivo: 'sem_veiculo', slug: 'cotar_seguro', faltando: 'vehicle.plate' },
        dispara: lambda {
          ready_connection
          bound_para(cotacao).execute({ 'name' => 'cotar_seguro', 'arguments' => { item: 'Bem', produto: 'auto', cpf: '04297912678' }.to_json },
                                      delivery: delivery)
          expect(Autonomia::Agents::ToolRun.count).to be_zero
        }
      },
      'recusas.rb#conferencia_do_que_falta#1' => {
        espera: { motivo: 'faltam_dados', slug: 'cotar_seguro', faltando: /[a-zA-Z.,]*insured\.document[a-zA-Z.,]*/ },
        dispara: lambda {
          ready_connection
          bound_para(cotacao).execute({ 'name' => 'cotar_seguro',
                                        'arguments' => { item: 'Carro', produto: 'auto', vehicle: { plate: 'ABC1D23' } }.to_json },
                                      delivery: delivery)
        }
      },
      # A consulta de placa (entrega 2): placa vazia, sem sessão viva no turno, placa fora do
      # formato, portal mudo.
      'vehicle_lookup.rb#call#1' => {
        espera: { motivo: 'placa_invalida', slug: 'consultar_placa' },
        dispara: lambda {
          ready_connection
          bound_para(placa).execute({ 'name' => 'consultar_placa', 'arguments' => { placa: '' }.to_json }, delivery: delivery)
        }
      },
      'vehicle_lookup.rb#call#2' => {
        espera: { motivo: 'consulta_de_placa_indisponivel', slug: 'consultar_placa' },
        dispara: lambda {
          ready_connection.forget_session!
          bound_para(placa).execute({ 'name' => 'consultar_placa', 'arguments' => { placa: 'ABC1D23' }.to_json }, delivery: delivery)
        }
      },
      'vehicle_lookup.rb#call#3' => {
        espera: { motivo: 'placa_invalida', slug: 'consultar_placa' },
        dispara: lambda {
          ready_connection
          bound_para(placa).execute({ 'name' => 'consultar_placa', 'arguments' => { placa: 'ABC' }.to_json }, delivery: delivery)
        }
      },
      'vehicle_lookup.rb#call#4' => {
        espera: { motivo: 'consulta_de_placa_indisponivel', slug: 'consultar_placa' },
        dispara: lambda {
          ready_connection
          connector = Autonomia::Insurance::Connector.client
          allow(Autonomia::Insurance::Connector).to receive(:client).and_return(connector)
          allow(connector).to receive(:vehicle_lookup).and_raise(Autonomia::Insurance::Connector::Error.new(:unavailable, 'mudo'))
          bound_para(placa).execute({ 'name' => 'consultar_placa', 'arguments' => { placa: 'ABC1D23' }.to_json }, delivery: delivery)
        }
      },
      # A consulta de CEP (autonomia-adapters#87): CEP vazio, sem sessão viva no turno, portal mudo, e o
      # CEP que o portal não conhece, que volta com a pergunta ao cliente (o mock responde como o adapter).
      'cep_lookup.rb#call#1' => {
        espera: { motivo: 'cep_invalido', slug: 'consultar_cep' },
        dispara: lambda {
          ready_connection
          bound_para(consulta_de_cep).execute({ 'name' => 'consultar_cep', 'arguments' => { cep: '' }.to_json },
                                              delivery: delivery)
        }
      },
      'cep_lookup.rb#call#2' => {
        espera: { motivo: 'consulta_de_cep_indisponivel', slug: 'consultar_cep' },
        dispara: lambda {
          ready_connection.forget_session!
          bound_para(consulta_de_cep).execute({ 'name' => 'consultar_cep', 'arguments' => { cep: '01310100' }.to_json },
                                              delivery: delivery)
        }
      },
      'cep_lookup.rb#call#3' => {
        espera: { motivo: 'consulta_de_cep_indisponivel', slug: 'consultar_cep' },
        dispara: lambda {
          ready_connection
          connector = Autonomia::Insurance::Connector.client
          allow(Autonomia::Insurance::Connector).to receive(:client).and_return(connector)
          allow(connector).to receive(:cep_lookup).and_raise(Autonomia::Insurance::Connector::Error.new(:unavailable, 'mudo'))
          bound_para(consulta_de_cep).execute({ 'name' => 'consultar_cep', 'arguments' => { cep: '01310100' }.to_json },
                                              delivery: delivery)
        }
      },
      'cep_lookup.rb#perguntar#1' => {
        espera: { motivo: 'cep_sem_endereco', slug: 'consultar_cep', faltando: 'cep' },
        dispara: lambda {
          ready_connection
          bound_para(consulta_de_cep).execute({ 'name' => 'consultar_cep', 'arguments' => { cep: '99999999' }.to_json },
                                              delivery: delivery)
        }
      },
      # A busca de atividade do empresarial (chat#641): sem termo, sem sessão viva, termo que o adapter recusa
      # como pergunta, e portal mudo.
      'atividade_lookup.rb#call#1' => {
        espera: { motivo: 'atividade_sem_termos', slug: 'buscar_atividade' },
        dispara: lambda {
          ready_connection
          buscar_atividade([])
        }
      },
      'atividade_lookup.rb#call#2' => {
        espera: { motivo: 'busca_de_atividade_indisponivel', slug: 'buscar_atividade' },
        dispara: lambda {
          ready_connection.forget_session!
          buscar_atividade(['escritorio'])
        }
      },
      'atividade_lookup.rb#call#3' => {
        espera: { motivo: 'atividade_sem_termos', slug: 'buscar_atividade' },
        dispara: lambda {
          ready_connection
          buscar_atividade(['ab'])
        }
      },
      'atividade_lookup.rb#call#4' => {
        espera: { motivo: 'busca_de_atividade_indisponivel', slug: 'buscar_atividade' },
        dispara: lambda {
          ready_connection
          connector = Autonomia::Insurance::Connector.client
          allow(Autonomia::Insurance::Connector).to receive(:client).and_return(connector)
          allow(connector).to receive(:atividade_lookup).and_raise(Autonomia::Insurance::Connector::Error.new(:unavailable, 'mudo'))
          buscar_atividade(['escritorio'])
        }
      },
      # Ramo que o adapter não tem: recusa na conferência (nenhuma execução aberta) e no envio.
      'insurance_quote.rb#precheck#1' => {
        espera: { motivo: 'ramo_desconhecido', slug: 'cotar_seguro', faltando: 'produto' },
        dispara: lambda {
          ready_connection
          bound_para(cotacao).execute({ 'name' => 'cotar_seguro', 'arguments' => { item: 'Bem', produto: 'drone', dados: '{}' }.to_json },
                                      delivery: delivery)
          expect(Autonomia::Agents::ToolRun.count).to be_zero
        }
      },
      'insurance_quote.rb#start#2' => {
        espera: { motivo: 'ramo_desconhecido', slug: 'cotar_seguro', onde: 'envio', faltando: 'produto' },
        dispara: lambda {
          ready_connection
          rodar_job(cotacao, arguments: { 'produto' => 'drone', 'dados' => '{}' })
        }
      },
      # Conversa 7150 (26/09/2026): no Agente de Cotação, ramo sem especialista nesta conta é recusado na conferência
      # (nenhuma execução aberta) e no envio, antes do adapter.
      'ramo_sem_especialista.rb#conferencia_sem_especialista#1' => {
        espera: { motivo: 'ramo_sem_especialista', slug: 'cotar_seguro', faltando: 'produto' },
        dispara: lambda {
          ready_connection
          agent.update_columns(agent_type: 'insurance_quote') # rubocop:disable Rails/SkipsModelValidations
          bound_para(cotacao).execute({ 'name' => 'cotar_seguro', 'arguments' => { item: 'Bem', produto: 'vida', dados: '{}' }.to_json },
                                      delivery: delivery)
          expect(Autonomia::Agents::ToolRun.count).to be_zero
        }
      },
      'insurance_quote.rb#recusa_do_envio#1' => {
        espera: { motivo: 'ramo_sem_especialista', slug: 'cotar_seguro', onde: 'envio', faltando: 'produto' },
        dispara: lambda {
          ready_connection
          agent.update_columns(agent_type: 'insurance_quote') # rubocop:disable Rails/SkipsModelValidations
          rodar_job(cotacao, arguments: { 'produto' => 'vida', 'dados' => '{}' })
        }
      },
      # #470: o `quote/start` recusa a entrada (a consulta de CPF não achou a pessoa).
      'envio.rb#recusa_da_entrada#1' => {
        espera: { motivo: 'faltam_dados', slug: 'cotar_seguro', onde: 'envio', faltando: 'insured.birthDate,insured.gender' },
        dispara: lambda {
          ready_connection
          connector = Autonomia::Insurance::Connector.client
          allow(Autonomia::Insurance::Connector).to receive(:client).and_return(connector)
          issues = ['insured.birthDate: Required', 'insured.gender: Required']
          allow(connector).to receive(:quote_start)
            .and_raise(Autonomia::Insurance::Connector::Error.new(:validation, 'invalid', { 'issues' => issues }))
          dados = { segurado: { nome: 'Fulano', cpfCnpj: '04297912678' },
                    configuracoes: { marca: 'Caloi', valorMercado: 8000, numeroSerie: 'SN-1' } }
          rodar_job(cotacao, arguments: { 'produto' => 'bike', 'dados' => dados.to_json })
        }
      },
      'telemetria_do_envio.rb#recusa_do_start#1' => {
        espera: { motivo: 'faltam_dados', onde: 'envio', faltando: 'insured.document' },
        dispara: lambda {
          rodar_job(build_async_tool(handle: { 'recusa' => 'faltam_dados', 'faltando' => ['insured.document'] }))
        }
      },
      # As ferramentas SÍNCRONAS de verdade: a de ramos, em JSON; a de condições gerais, em prosa.
      'insurance_capabilities.rb#call#1' => {
        espera: { motivo: 'capabilities_unavailable', slug: 'consultar_produtos_cotacao' },
        dispara: lambda {
          allow(Autonomia::Insurance::Connection).to receive(:for_account).and_raise('X-Amz-Signature=abc')
          bound_para(Autonomia::Agents::Tools::Native::InsuranceCapabilities).execute({ 'arguments' => '{}' }, delivery: delivery)
        }
      },
      # Desde o #3035 a seguradora é opcional (catálogo): a única recusa que sobra é a da pergunta vazia.
      'insurance_general_conditions.rb#call#1' => {
        espera: { motivo: 'condicoes_sem_pergunta', slug: 'consultar_condicoes_gerais', faltando: 'pergunta' },
        dispara: lambda {
          bound_para(Autonomia::Agents::Tools::Native::InsuranceGeneralConditions)
            .execute({ 'arguments' => { seguradora: 'Porto' }.to_json }, delivery: delivery)
        }
      },
      # A ferramenta da Lia (fatia 2 do #420) sem contexto de entrega (Testar, Copiloto, playground): não há conversa
      # para ler a cotação nem turno para receber a lista.
      'insurance_quote_result.rb#call#1' => {
        espera: { motivo: 'lista_indisponivel_nesta_superficie', slug: 'ver_resultado_da_cotacao', conversa: '-' },
        dispara: lambda {
          bound_para(Autonomia::Agents::Tools::Native::InsuranceQuoteResult)
            .execute({ 'name' => 'ver_resultado_da_cotacao', 'arguments' => { seguradora: nil }.to_json })
        }
      },
      # A proposta de uma seguradora (entrega 8b, #459) sem contexto de entrega: não há conversa para ler a cotação
      # nem para receber o arquivo.
      'insurance_quote_proposal.rb#call#1' => {
        espera: { motivo: 'lista_indisponivel_nesta_superficie', slug: 'enviar_proposta_da_seguradora', conversa: '-' },
        dispara: lambda {
          bound_para(Autonomia::Agents::Tools::Native::InsuranceQuoteProposal)
            .execute({ 'name' => 'enviar_proposta_da_seguradora', 'arguments' => { seguradora: 'Porto' }.to_json })
        }
      }
    }.merge(gatilhos_da_agenda).merge(gatilhos_dos_cartoes)
  end

  # #1479 F3: o mapa e o contato da página de agendamento, com a Fase 2 e a flag ligadas e a página escolhida no agente.
  # `com_dado: false` deixa a página sem local com coordenada e sem telefone.
  def cartoes_prontos(com_dado: true)
    Autonomia::Agents::Fase2.ligar!(account)
    account.enable_features!('agentes_enviar_local_e_contato')
    host = create(:user, account: account, role: :agent)
    centro = { 'type' => 'in_person', 'label' => 'Centro', 'address' => 'Rua Direita, 100' }
    paulista = { 'type' => 'in_person', 'label' => 'Paulista', 'address' => 'Av. Paulista, 1000' }
    pagina = create_booking_profile(account: account, host: host, locations: [centro, paulista])
    ponto = { 'latitude' => -23.55, 'longitude' => -46.63 }
    pagina.update_columns(locations: [centro.merge(ponto), paulista.merge(ponto)], contact_phone: '+551140000473') if com_dado # rubocop:disable Rails/SkipsModelValidations
    agent.update!(config: agent.config.merge('booking_page_id' => pagina.id))
  end

  def no_cartao(native, argumentos, entrega: delivery)
    bound_para(native).execute({ 'name' => native.slug, 'arguments' => argumentos.to_json }, delivery: entrega)
  end

  def gatilhos_dos_cartoes # rubocop:disable Metrics/MethodLength -- um gatilho por saída dos cartões
    localizacao = Autonomia::Agents::Tools::Native::EnviarLocalizacao
    contato = Autonomia::Agents::Tools::Native::EnviarContato
    {
      'enviar_localizacao.rb#call#1' => {
        espera: { motivo: 'cartao_sem_conversa', slug: 'enviar_localizacao', conversa: '-' },
        dispara: -> { cartoes_prontos && no_cartao(localizacao, { local_id: 'x' }, entrega: nil) }
      },
      'enviar_localizacao.rb#call#2' => {
        espera: { motivo: 'cartao_sem_dado', slug: 'enviar_localizacao' },
        dispara: -> { cartoes_prontos(com_dado: false) && no_cartao(localizacao, {}) }
      },
      'enviar_localizacao.rb#call#3' => {
        espera: { motivo: 'cartao_local_invalido', slug: 'enviar_localizacao' },
        dispara: -> { cartoes_prontos && no_cartao(localizacao, { local_id: 'nao-existe' }) }
      },
      'enviar_contato.rb#call#1' => {
        espera: { motivo: 'cartao_sem_conversa', slug: 'enviar_contato', conversa: '-' },
        dispara: -> { cartoes_prontos && no_cartao(contato, {}, entrega: nil) }
      },
      'enviar_contato.rb#call#2' => {
        espera: { motivo: 'cartao_sem_dado', slug: 'enviar_contato' },
        dispara: -> { cartoes_prontos(com_dado: false) && no_cartao(contato, {}) }
      }
    }
  end

  # A agenda da IA (#1196): página escolhida no agente, agenda ligada na conta, segunda-feira 08:00 em São Paulo.
  def agenda_pronta
    travel_to Time.utc(2026, 10, 12, 11, 0, 0)
    account.enable_features!('crm_booking_v2')
    allow(Crm::Cards::Broadcaster).to receive(:broadcast)
    mundo = build_booking_world(account: account)
    agent.update!(config: agent.config.merge('booking_page_id' => mundo.profile.id))
    mundo
  end

  def na_agenda(native, argumentos, entrega: delivery)
    with_modified_env(CRM_KANBAN_ENABLED: 'true', CRM_CALENDAR_MEETINGS_ENABLED: 'true') do
      bound_para(native).execute({ 'name' => native.slug, 'arguments' => argumentos.to_json }, delivery: entrega)
    end
  end

  def agendar_com_telefone
    conversation.contact.update!(phone_number: '+5521988887777')
    na_agenda(Autonomia::Agents::Tools::Native::AgendarReuniao, { inicio: '2026-10-20T10:00:00-03:00', cliente_confirmou: true })
  end

  # #1307: página com um link por pessoa e duas pessoas que podem atender (o responsável do mundo e uma colega).
  def duas_pessoas_na_agenda
    mundo = agenda_pronta
    mundo.profile.update!(assignment_mode: :per_agent, default_assignee: nil)
    [mundo.host, create(:user, account: account, role: :agent)].each do |user|
      mundo.profile.agent_booking_links.create!(account: account, agent: user)
    end
    mundo
  end

  def booker_que_falha_com(codigo)
    booker = instance_double(Crm::BookingV2::Booker)
    allow(Crm::BookingV2::Booker).to receive(:new).and_return(booker)
    allow(booker).to receive(:perform).and_raise(ArgumentError, codigo)
  end

  def gatilhos_da_agenda # rubocop:disable Metrics/MethodLength, Metrics/AbcSize -- um gatilho por saída da agenda
    horarios = Autonomia::Agents::Tools::Native::HorariosDisponiveis
    agendar = Autonomia::Agents::Tools::Native::AgendarReuniao
    {
      'agenda.rb#recusa_da_pagina#1' => {
        espera: { motivo: 'agenda_sem_pagina', slug: 'horarios_disponiveis' },
        dispara: lambda {
          agenda_pronta
          agent.update_columns(config: agent.config.merge('booking_page_id' => 0)) # rubocop:disable Rails/SkipsModelValidations
          na_agenda(horarios, {})
        }
      },
      # #1305: sem ninguém para atender é motivo próprio, o mesmo `ai_status` da tela de páginas.
      'agenda.rb#recusa_da_pagina#2' => {
        espera: { motivo: 'agenda_sem_responsavel', slug: 'horarios_disponiveis' },
        dispara: lambda {
          mundo = agenda_pronta
          AccountUser.find_by(account: account, user: mundo.host).destroy!
          na_agenda(horarios, {})
        }
      },
      # A página no ar, mas quem atende pausou Meus horários: a IA diz isso em vez de "sem horários".
      'agenda.rb#recusa_da_pagina#3' => {
        espera: { motivo: 'agenda_de_quem_atende_pausada', slug: 'horarios_disponiveis' },
        dispara: lambda {
          mundo = agenda_pronta
          Crm::AgentAvailability.create!(account: account, user: mundo.host, paused: true)
          na_agenda(horarios, {})
        }
      },
      'agenda.rb#recusa_da_pagina#4' => {
        espera: { motivo: 'agenda_pagina_pausada', slug: 'horarios_disponiveis' },
        dispara: lambda {
          agenda_pronta.profile.update!(enabled: false)
          na_agenda(horarios, {})
        }
      },
      # #1307: o pessoa_id que o modelo mandou não é de nenhuma pessoa liberada (forjado).
      'agenda_com_quem.rb#recusa_da_pessoa#1' => {
        espera: { motivo: 'agenda_pessoa_nao_liberada', slug: 'horarios_disponiveis' },
        dispara: lambda {
          agenda_pronta
          na_agenda(horarios, { pessoa_id: 999_999 })
        }
      },
      'agenda_com_quem.rb#recusa_da_pessoa#2' => {
        espera: { motivo: 'agenda_pessoa_pausada', slug: 'horarios_disponiveis' },
        dispara: lambda {
          mundo = duas_pessoas_na_agenda
          Crm::AgentAvailability.create!(account: account, user: mundo.host, paused: true)
          na_agenda(horarios, { pessoa_id: mundo.host.id })
        }
      },
      'agenda_com_quem.rb#recusa_pessoa_obrigatoria#1' => {
        espera: { motivo: 'agenda_pessoa_obrigatoria', slug: 'agendar_reuniao' },
        dispara: lambda {
          duas_pessoas_na_agenda
          agendar_com_telefone
          expect(Crm::Meeting.count).to eq(0)
        }
      },
      'agenda.rb#recusa_sem_horarios#1' => {
        espera: { motivo: 'agenda_sem_horarios', slug: 'horarios_disponiveis' },
        dispara: lambda {
          agenda_pronta.profile.update_columns(working_hours: { 'start_hour' => 9, 'end_hour' => 17, 'weekdays' => [] }) # rubocop:disable Rails/SkipsModelValidations
          na_agenda(horarios, {})
        }
      },
      'agenda.rb#parametro_invalido#1' => {
        espera: { motivo: 'agenda_parametro_invalido', slug: 'horarios_disponiveis' },
        dispara: lambda {
          agenda_pronta
          na_agenda(horarios, { data: 'amanhã cedo' })
        }
      },
      'agendar_reuniao.rb#call#1' => {
        espera: { motivo: 'agenda_sem_conversa', slug: 'agendar_reuniao', conversa: '-' },
        dispara: lambda {
          agenda_pronta
          na_agenda(agendar, { inicio: '2026-10-20T10:00:00-03:00' }, entrega: nil)
        }
      },
      'agendar_reuniao.rb#call#2' => {
        espera: { motivo: 'agenda_turno_de_evento', slug: 'agendar_reuniao' },
        dispara: lambda {
          agenda_pronta
          evento = Autonomia::Agents::Tools::Delivery.new(conversation: conversation, agent_inbox: agent_inbox, evento: 'resultado_pronto')
          na_agenda(agendar, { inicio: '2026-10-20T10:00:00-03:00' }, entrega: evento)
        }
      },
      'agendar_reuniao.rb#recusa_do_pedido#2' => {
        espera: { motivo: 'agenda_sem_email', slug: 'agendar_reuniao' },
        dispara: lambda {
          agenda_pronta.profile.update_columns(locations: [{ 'type' => 'google_meet' }]) # rubocop:disable Rails/SkipsModelValidations
          conversation.contact.update!(phone_number: '+5521988887777', email: nil)
          na_agenda(agendar, { inicio: '2026-10-20T10:00:00-03:00', local: 'google_meet', cliente_confirmou: true })
        }
      },
      'agendar_reuniao.rb#recusa_do_pedido#1' => {
        espera: { motivo: 'agenda_sem_telefone', slug: 'agendar_reuniao' },
        dispara: lambda {
          agenda_pronta
          conversation.contact.update!(phone_number: nil)
          na_agenda(agendar, { inicio: '2026-10-20T10:00:00-03:00', cliente_confirmou: true })
        }
      },
      # #1305: a confirmação do cliente é decidida pelo modelo; sem `true`, nada é marcado.
      'agendar_reuniao.rb#recusa_sem_confirmacao#1' => {
        espera: { motivo: 'agenda_sem_confirmacao', slug: 'agendar_reuniao' },
        dispara: lambda {
          agenda_pronta
          na_agenda(agendar, { inicio: '2026-10-20T10:00:00-03:00', cliente_confirmou: false })
          expect(Crm::Meeting.count).to eq(0)
        }
      },
      'agendar_reuniao.rb#tratar_erro#1' => {
        espera: { motivo: 'agenda_limite_de_reunioes', slug: 'agendar_reuniao' },
        dispara: lambda {
          agenda_pronta
          booker_que_falha_com('too_many_open')
          agendar_com_telefone
        }
      },
      'agendar_reuniao.rb#tratar_erro#2' => {
        espera: { motivo: 'agenda_indisponivel', slug: 'agendar_reuniao' },
        dispara: lambda {
          agenda_pronta
          booker_que_falha_com('no_stage_configured')
          agendar_com_telefone
        }
      },
      'agendar_reuniao.rb#novas_opcoes#1' => {
        espera: { motivo: 'agenda_horario_ocupado', slug: 'agendar_reuniao' },
        dispara: lambda {
          create_internal_meeting(world: agenda_pronta, starts_at: Time.iso8601('2026-10-20T10:00:00-03:00'))
          agendar_com_telefone
          expect(Crm::Meeting.count).to eq(1)
        }
      },
      # #3211: as falhas da Universal nas ferramentas do Seguro Viagem.
      'falhas.rb#recusado#1' => {
        espera: { motivo: 'acesso_recusado', slug: 'cotar_seguro_viagem' },
        dispara: -> { falha_da_universal('acesso_recusado') }
      },
      'falhas.rb#indisponivel#1' => {
        espera: { motivo: 'indisponivel', slug: 'cotar_seguro_viagem' },
        dispara: -> { falha_da_universal('indisponivel') }
      },
      'falhas.rb#invalido#1' => {
        espera: { motivo: 'pedido_invalido', slug: 'cotar_seguro_viagem' },
        dispara: -> { falha_da_universal('pedido_invalido') }
      },
      'falhas.rb#sem_link#1' => {
        espera: { motivo: 'sem_link', slug: 'cotar_seguro_viagem' },
        dispara: lambda {
          Autonomia::Agents::Tools::Native::SeguroViagem::Falhas.sem_link(acao: 'cotar_seguro_viagem', agent: agent,
                                                                          conversation: conversation)
        }
      },
      # #3265: o 400 da compra, depois do resumo confirmado, pelo caminho real (a compra recusada pela Universal).
      'falhas.rb#compra_recusada#1' => {
        espera: { motivo: 'compra_recusada', slug: 'gerar_proposta_seguro_viagem' },
        dispara: lambda {
          stub_request(:post, "#{Autonomia::Seguradoras::Universal::Cliente.base_url}/v1/Compras")
            .to_return(status: 400, body: { 'status' => 400, 'message' => 'Recusado' }.to_json)
          propor_viagem(proposta_de_viagem, endereco: { 'cep' => '01310100', 'cidade' => 'São Paulo', 'uf' => 'SP' })
        }
      },
      # #3697: a compra recusada enquanto vale uma compra anterior sem resposta (o carrinho que ficou preso).
      'compra_sem_resposta.rb#tratar#1' => {
        espera: { motivo: 'compra_sem_resposta_presa', slug: 'gerar_proposta_seguro_viagem' },
        dispara: lambda {
          stub_request(:post, "#{Autonomia::Seguradoras::Universal::Cliente.base_url}/v1/Compras")
            .to_return(status: 400, body: { 'status' => 400, 'message' => 'Recusado' }.to_json)
          marca = { 'compra_sem_resposta' => { 'chave' => 'anterior', 'codigo_do_plano' => 'P1', 'tentada_em' => Time.current.iso8601 } }
          propor_viagem(proposta_de_viagem, endereco: { 'cep' => '01310100', 'cidade' => 'São Paulo', 'uf' => 'SP' }, proposta: marca)
        }
      },
      # #3273: as falhas da Justos nas ferramentas do Seguro Auto (os gatilhos das recusas próprias de cada
      # ferramenta entram com elas).
      'falhas_do_auto.rb#recusado#1' => {
        espera: { motivo: 'acesso_recusado', slug: 'cotar_seguro_auto' },
        dispara: -> { falha_da_justos('acesso_recusado') }
      },
      'falhas_do_auto.rb#indisponivel#1' => {
        espera: { motivo: 'indisponivel', slug: 'cotar_seguro_auto' },
        dispara: -> { falha_da_justos('indisponivel') }
      },
      'falhas_do_auto.rb#invalido#1' => {
        espera: { motivo: 'pedido_invalido', slug: 'cotar_seguro_auto' },
        dispara: -> { falha_da_justos('pedido_invalido') }
      },
      'falhas_do_auto.rb#modificado#1' => {
        espera: { motivo: 'veiculo_modificado', slug: 'cotar_seguro_auto' },
        dispara: -> { falha_da_justos('veiculo_modificado') }
      },
      'falhas_do_auto.rb#proposta_recusada#1' => {
        espera: { motivo: 'proposta_recusada', slug: 'gerar_proposta_seguro_auto', detalhe: '422' },
        dispara: lambda {
          erro = Autonomia::Seguradoras::Justos::Cliente::Erro.new('pedido_invalido', mensagem_da_seguradora: 'recusada', status: 422)
          Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto
            .tratar_proposta(erro, acao: 'gerar_proposta_seguro_auto', agent: agent, conversation: conversation, cotacao_id: 1)
        }
      },
      'falhas_do_auto.rb#proposta_incerta#1' => {
        espera: { motivo: 'proposta_auto_incerta', slug: 'gerar_proposta_seguro_auto' },
        dispara: lambda {
          erro = Autonomia::Seguradoras::Justos::Cliente::Erro.new('indisponivel')
          Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto
            .tratar_proposta(erro, acao: 'gerar_proposta_seguro_auto', agent: agent, conversation: conversation, cotacao_id: 1)
        }
      },
      # T14 correção 1: o 400 do convert com proposta ativa para o chassi na Justos (feita por outro caminho).
      'falhas_do_auto.rb#proposta_ativa#1' => {
        espera: { motivo: 'proposta_ativa_na_justos', slug: 'gerar_proposta_seguro_auto', detalhe: '400' },
        dispara: lambda {
          erro = Autonomia::Seguradoras::Justos::Cliente::Erro.new('pedido_invalido', status: 400,
                                                                                      erro_da_seguradora: 'proposal_already_exists_for_chassis')
          Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto
            .tratar_proposta(erro, acao: 'gerar_proposta_seguro_auto', agent: agent, conversation: conversation, cotacao_id: 1)
        }
      },
      # T14 correção 3: as falhas do convert que o cliente resolve e o 2xx sem registro.
      'falhas_do_convert.rb#email_de_outro_cpf#1' => {
        espera: { motivo: 'email_de_outro_cpf', slug: 'gerar_proposta_seguro_auto', detalhe: '400' },
        dispara: lambda {
          erro = Autonomia::Seguradoras::Justos::Cliente::Erro.new('pedido_invalido', status: 400, erro_da_seguradora: 'cpf_does_not_match')
          Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto
            .tratar_proposta(erro, acao: 'gerar_proposta_seguro_auto', agent: agent, conversation: conversation, cotacao_id: 1)
        }
      },
      'falhas_do_convert.rb#versao_nao_confere#1' => {
        espera: { motivo: 'versao_fipe_nao_confere', slug: 'gerar_proposta_seguro_auto', detalhe: '404' },
        dispara: lambda {
          erro = Autonomia::Seguradoras::Justos::Cliente::Erro.new('pedido_invalido', status: 404, erro_da_seguradora: 'vehicle_not_found')
          Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoConvert
            .versao_nao_confere(erro, acao: 'gerar_proposta_seguro_auto', agent: agent, conversation: conversation)
        }
      },
      'falhas_do_convert.rb#proposta_sem_registro#1' => {
        espera: { motivo: 'proposta_auto_sem_registro', slug: 'gerar_proposta_seguro_auto' },
        dispara: lambda {
          Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoConvert
            .proposta_sem_registro(acao: 'gerar_proposta_seguro_auto', agent: agent, conversation: conversation, cotacao_id: 1)
        }
      },
      # #3967: as recusas do Seguro Garantia, pelo `Bound` e com a Akad por WebMock (`AkadGarantia`).
      'falhas_da_garantia.rb#recusado#1' => {
        espera: { motivo: 'acesso_recusado', slug: 'cotar_seguro_garantia' },
        dispara: -> { falha_da_akad('acesso_recusado') }
      },
      'falhas_da_garantia.rb#sem_permissao#1' => {
        espera: { motivo: 'acesso_recusado', slug: 'cotar_seguro_garantia' },
        dispara: -> { falha_da_akad('sem_permissao') }
      },
      'falhas_da_garantia.rb#indisponivel#1' => {
        espera: { motivo: 'indisponivel', slug: 'cotar_seguro_garantia' },
        dispara: -> { falha_da_akad('indisponivel') }
      },
      'falhas_da_garantia.rb#invalido#1' => {
        espera: { motivo: 'pedido_invalido', slug: 'cotar_seguro_garantia' },
        dispara: -> { falha_da_akad('pedido_invalido') }
      },
      'falhas_da_garantia.rb#nao_encontrado#1' => {
        espera: { motivo: 'quem_pede_nao_encontrado', slug: 'cotar_seguro_garantia', faltando: 'documento_de_quem_pede' },
        dispara: -> { falha_da_akad('cnpj_nao_encontrado') }
      },
      'falhas_da_garantia.rb#nao_aceito#1' => {
        espera: { motivo: 'quem_pede_nao_aceito', slug: 'cotar_seguro_garantia' },
        dispara: -> { falha_da_akad('segurado_nao_aceito') }
      },
      # #3991: o caso que ele não cota vai montado à equipe.
      'montar_caso_garantia.rb#call#1' => {
        espera: { motivo: 'garantia_sem_conversa', slug: 'montar_caso_garantia', conversa: '-' },
        dispara: -> { garantia_por(:MontarCasoGarantia, { 'caso' => 'aditivo' }, entrega: nil) }
      },
      'montar_caso_garantia.rb#call#2' => {
        espera: { motivo: 'dados_da_garantia', slug: 'montar_caso_garantia', faltando: 'caso' },
        dispara: -> { garantia_por(:MontarCasoGarantia, { 'caso' => 'licitante' }) }
      },
      'montar_caso_garantia.rb#call#3' => {
        espera: { motivo: 'dados_da_garantia', slug: 'montar_caso_garantia', faltando: 'nao_tem' },
        dispara: -> { garantia_por(:MontarCasoGarantia, { 'caso' => 'aditivo', 'nao_tem' => %w[apolice_anterior] }) }
      },
      'ler_edital_garantia.rb#call#1' => {
        espera: { motivo: 'garantia_sem_conversa', slug: 'ler_edital_garantia', conversa: '-' },
        dispara: -> { garantia_por(:LerEditalGarantia, {}, entrega: nil) }
      },
      'ler_edital_garantia.rb#call#2' => {
        espera: { motivo: 'turno_superado', slug: 'ler_edital_garantia' },
        dispara: lambda {
          turno_do_cliente_superado
          garantia_por(:LerEditalGarantia, {})
        }
      },
      'ler_edital_garantia.rb#do_link#1' => {
        espera: { motivo: 'link_sem_edital', slug: 'ler_edital_garantia' },
        dispara: -> { garantia_por(:LerEditalGarantia, { 'link_do_edital' => 'https://exemplo.invalid/edital' }) }
      },
      'ler_edital_garantia.rb#do_arquivo#1' => {
        espera: { motivo: 'edital_nao_veio', slug: 'ler_edital_garantia' },
        dispara: -> { garantia_por(:LerEditalGarantia, {}) }
      },
      'ler_edital_garantia.rb#ilegivel#1' => {
        espera: { motivo: 'edital_ilegivel', slug: 'ler_edital_garantia' },
        dispara: lambda {
          edital_do_cliente
          ilegivel = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Arquivo::Ilegivel
          allow(Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Arquivo).to receive(:new).and_raise(ilegivel, 'nao_abriu')
          garantia_por(:LerEditalGarantia, {})
        }
      },
      'ler_edital_garantia.rb#indisponivel#1' => {
        espera: { motivo: 'leitura_indisponivel', slug: 'ler_edital_garantia' },
        dispara: lambda {
          edital_do_cliente
          sem_leitura = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Leitura::SemLeitura
          allow(Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Leitura).to receive(:new).and_raise(sem_leitura)
          garantia_por(:LerEditalGarantia, {})
        }
      },
      'conferir_empresa_garantia.rb#call#1' => {
        espera: { motivo: 'garantia_sem_conversa', slug: 'conferir_empresa_garantia', conversa: '-' },
        dispara: -> { garantia_por(:ConferirEmpresaGarantia, { 'cnpj_da_empresa' => AkadGarantia::EMPRESA }, entrega: nil) }
      },
      'conferir_empresa_garantia.rb#recusa_do_numero#1' => {
        espera: { motivo: 'cpf_no_lugar_do_cnpj', slug: 'conferir_empresa_garantia', faltando: 'cnpj_da_empresa' },
        dispara: -> { garantia_por(:ConferirEmpresaGarantia, { 'cnpj_da_empresa' => AkadGarantia::CPF }) }
      },
      'conferir_empresa_garantia.rb#recusa_do_numero#2' => {
        espera: { motivo: 'dados_da_garantia', slug: 'conferir_empresa_garantia', faltando: 'cnpj_da_empresa' },
        dispara: -> { garantia_por(:ConferirEmpresaGarantia, { 'cnpj_da_empresa' => '1' }) }
      },
      'conferir_empresa_garantia.rb#call#2' => {
        espera: { motivo: 'turno_superado', slug: 'conferir_empresa_garantia' },
        dispara: lambda {
          turno_do_cliente_superado
          garantia_por(:ConferirEmpresaGarantia, { 'cnpj_da_empresa' => AkadGarantia::EMPRESA })
        }
      },
      'ferramenta.rb#recusa_da_troca#1' => {
        espera: { motivo: 'cnpj_de_quem_pede', slug: 'conferir_empresa_garantia' },
        dispara: -> { garantia_por(:ConferirEmpresaGarantia, { 'cnpj_da_empresa' => AkadGarantia::ORGAO }) }
      },
      'conferir_empresa_garantia.rb#conferir#1' => {
        espera: { motivo: 'empresas_demais', slug: 'conferir_empresa_garantia' },
        dispara: lambda {
          tres_empresas_conferidas
          garantia_por(:ConferirEmpresaGarantia, { 'cnpj_da_empresa' => AkadGarantia::EMPRESA })
        }
      },
      'cotar_seguro_garantia.rb#call#1' => {
        espera: { motivo: 'garantia_sem_conversa', slug: 'cotar_seguro_garantia', conversa: '-' },
        dispara: -> { garantia_por(:CotarSeguroGarantia, licitacao, entrega: nil) }
      },
      'cotar_seguro_garantia.rb#recusa_do_pedido#1' => {
        espera: { motivo: 'dados_da_garantia', slug: 'cotar_seguro_garantia', faltando: 'objeto' },
        dispara: -> { garantia_por(:CotarSeguroGarantia, licitacao(objeto: nil)) }
      },
      'cotar_seguro_garantia.rb#acrescimo_com_a_equipe#1' => {
        espera: { motivo: 'acrescimo_com_a_equipe', slug: 'cotar_seguro_garantia' },
        dispara: -> { garantia_por(:CotarSeguroGarantia, judicial('civel', acrescimo: 35)) }
      },
      'cotar_seguro_garantia.rb#ja_comecou#1' => {
        espera: { motivo: 'contrato_ja_comecou', slug: 'cotar_seguro_garantia' },
        dispara: lambda {
          contrato = { modalidade: 'executante', tipo_de_contrato: 'servico', cobertura_trabalhista: false }
          garantia_por(:CotarSeguroGarantia, licitacao(**contrato, inicio: 1.year.ago.to_date.iso8601, fim: 1.year.from_now.to_date.iso8601))
        }
      },
      'cotar_seguro_garantia.rb#recusa_do_turno#1' => {
        espera: { motivo: 'turno_superado', slug: 'cotar_seguro_garantia' },
        dispara: lambda {
          turno_do_cliente_superado
          garantia_por(:CotarSeguroGarantia, licitacao)
        }
      },
      'cotar_seguro_garantia.rb#recusa_da_empresa#1' => {
        espera: { motivo: 'empresas_demais', slug: 'cotar_seguro_garantia' },
        dispara: lambda {
          tres_empresas_conferidas
          garantia_por(:CotarSeguroGarantia, licitacao)
        }
      },
      'cotar_seguro_garantia.rb#recusa_da_empresa#2' => {
        espera: { motivo: 'empresa_com_a_equipe', slug: 'cotar_seguro_garantia' },
        dispara: lambda {
          recusada = akad_fixture('empresas').map { |item| item.merge('status' => 'DENIED') }
          garantia_por(:CotarSeguroGarantia, licitacao, empresas: recusada, analise: akad_fixture('analise_recusada'))
        }
      },
      'cotar_seguro_garantia.rb#recusa_do_deposito#1' => {
        espera: { motivo: 'deposito_acima_do_teto', slug: 'cotar_seguro_garantia', faltando: 'valor_da_garantia' },
        dispara: -> { garantia_por(:CotarSeguroGarantia, recursal(valor_da_garantia: 14_411.58)) }
      },
      'cotar_seguro_garantia.rb#com_a_equipe#1' => {
        espera: { motivo: 'valor_com_a_equipe', slug: 'cotar_seguro_garantia' },
        dispara: -> { garantia_por(:CotarSeguroGarantia, licitacao(valor_do_documento: 20_000)) }
      },
      'cotar_seguro_garantia.rb#cotar_agora#1' => {
        espera: { motivo: 'quem_pede_nao_encontrado', slug: 'cotar_seguro_garantia', faltando: 'documento_de_quem_pede' },
        dispara: -> { garantia_por(:CotarSeguroGarantia, licitacao, orgao: { status: 404 }) }
      },
      'cotar_seguro_garantia.rb#cotar_agora#2' => {
        espera: { motivo: 'consulta_de_cnpj_indisponivel', slug: 'cotar_seguro_garantia' },
        dispara: -> { garantia_por(:CotarSeguroGarantia, licitacao, orgao: { status: 500 }) }
      },
      'cotar_seguro_garantia.rb#multa_com_a_equipe#1' => {
        espera: { motivo: 'multa_com_a_equipe', slug: 'cotar_seguro_garantia' },
        dispara: lambda {
          # O início depois de hoje: um contrato que já começou há meses iria para a equipe antes da multa (#3991).
          multa = { modalidade: 'executante', tipo_de_contrato: 'servico', cobertura_trabalhista: false, cobertura_de_multas: true,
                    inicio: 2.days.from_now.to_date.iso8601, fim: 1.year.from_now.to_date.iso8601 }
          garantia_por(:CotarSeguroGarantia, licitacao(**multa), orgao: { codigo_natureza_juridica: 2062 })
        }
      },
      'cotar_seguro_garantia.rb#ja_cotando#1' => {
        espera: { motivo: 'garantia_em_andamento', slug: 'cotar_seguro_garantia' },
        dispara: lambda {
          allow(Redis::LockManager).to receive(:new).and_return(instance_double(Redis::LockManager, with_lock: false))
          garantia_por(:CotarSeguroGarantia, licitacao)
        }
      },
      'cotar_seguro_garantia.rb#responder#1' => {
        espera: { motivo: 'garantia_em_analise', slug: 'cotar_seguro_garantia' },
        dispara: lambda {
          em_analise = akad_fixture('cotacao').merge('moderationReasons' => ['limite'])
          garantia_por(:CotarSeguroGarantia, licitacao, cotacao: em_analise)
        }
      },
      'emitir_seguro_garantia.rb#call#1' => {
        espera: { motivo: 'garantia_sem_conversa', slug: 'emitir_seguro_garantia', conversa: '-' },
        dispara: -> { garantia_por(:EmitirSeguroGarantia, aceite_da_garantia, entrega: nil) }
      },
      'emitir_seguro_garantia.rb#call#2' => {
        espera: { motivo: 'sem_cotacao_de_garantia', slug: 'emitir_seguro_garantia', faltando: 'numero_da_minuta' },
        dispara: -> { garantia_por(:EmitirSeguroGarantia, aceite_da_garantia) }
      },
      'emitir_seguro_garantia.rb#recusa_dos_dados#1' => {
        espera: { motivo: 'emissao_turno_de_evento', slug: 'emitir_seguro_garantia' },
        dispara: lambda {
          cotacao_de_garantia(conversation, agent)
          lembrete = Autonomia::Agents::Tools::Delivery.new(conversation: conversation, agent_inbox: agent_inbox, evento: 'lembrete_de_vencimento')
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia, entrega: lembrete)
        }
      },
      'emitir_seguro_garantia.rb#recusa_dos_dados#2' => {
        espera: { motivo: 'emissao_sem_confirmacao', slug: 'emitir_seguro_garantia' },
        dispara: lambda {
          cotacao_de_garantia(conversation, agent)
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia(resumo_confirmado: false))
        }
      },
      'emitir_seguro_garantia.rb#recusa_dos_dados#3' => {
        espera: { motivo: 'emissao_sem_confirmacao', slug: 'emitir_seguro_garantia' },
        dispara: lambda {
          cotacao_de_garantia(conversation, agent)
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia(valor_garantido: 1))
        }
      },
      'supostos_na_emissao.rb#supostos_abertos#1' => {
        espera: { motivo: 'emissao_sem_confirmacao', slug: 'emitir_seguro_garantia' },
        dispara: lambda {
          cotacao_de_garantia(conversation, agent, garantia: { supostos: { 'inicio' => '2026-12-20' } })
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia)
        }
      },
      'emitir_seguro_garantia.rb#cliente_escreveu#1' => {
        espera: { motivo: 'turno_superado', slug: 'emitir_seguro_garantia' },
        dispara: lambda {
          cotacao_de_garantia(conversation, agent)
          do_sim = turno_do_sim(conversation, agent_inbox: agent_inbox)
          cliente_escreve(conversation, 'Espere')
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia, entrega: do_sim)
        }
      },
      'emitir_seguro_garantia.rb#recusa_do_sim#1' => {
        espera: { motivo: 'emissao_sem_confirmacao', slug: 'emitir_seguro_garantia' },
        dispara: lambda {
          do_sim = turno_do_sim(conversation, agent_inbox: agent_inbox)
          minuta_na_conversa(cotacao_de_garantia(conversation, agent))
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia, entrega: do_sim)
        }
      },
      'emitir_seguro_garantia.rb#minuta_saindo#1' => {
        espera: { motivo: 'minuta_nao_entregue', slug: 'emitir_seguro_garantia' },
        dispara: lambda {
          minuta_na_conversa(cotacao_de_garantia(conversation, agent))
          allow(Autonomia::Agents::Operate::SaidaDaMensagem).to receive(:saiu?).and_return(false)
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia)
        }
      },
      'emitir_seguro_garantia.rb#minuta_falhou#1' => {
        espera: { motivo: 'minuta_nao_entregue', slug: 'emitir_seguro_garantia' },
        dispara: lambda {
          cotacao_de_garantia(conversation, agent)
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia, minuta: 500)
        }
      },
      'emitir_seguro_garantia.rb#recusa_da_minuta#1' => {
        espera: { motivo: 'minuta_nao_entregue', slug: 'emitir_seguro_garantia' },
        dispara: lambda {
          cotacao_de_garantia(conversation, agent)
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia)
        }
      },
      'emitir_seguro_garantia.rb#em_andamento#1' => {
        espera: { motivo: 'emissao_em_andamento', slug: 'emitir_seguro_garantia' },
        dispara: lambda {
          minuta_na_conversa(cotacao_de_garantia(conversation, agent))
          Autonomia::Agents::EmissaoDeGarantia.create!(account: account, conversation: conversation, chave_da_garantia: 'g-1',
                                                       estado: 'emitindo', tentativa: 'outra', tentada_em: Time.current, parcelas: 1)
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia, entrega: turno_do_sim(conversation, agent_inbox: agent_inbox))
        }
      },
      'emitir_seguro_garantia.rb#incerta#1' => {
        espera: { motivo: 'emissao_incerta', slug: 'emitir_seguro_garantia' },
        dispara: lambda {
          minuta_na_conversa(cotacao_de_garantia(conversation, agent))
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia, entrega: turno_do_sim(conversation, agent_inbox: agent_inbox), emissao: 502)
        }
      },
      'emitir_seguro_garantia.rb#vencida#1' => {
        espera: { motivo: 'cotacao_de_garantia_vencida', slug: 'emitir_seguro_garantia' },
        dispara: lambda {
          minuta_na_conversa(cotacao_de_garantia(conversation, agent, expira_em: 1.hour.ago))
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia, entrega: turno_do_sim(conversation, agent_inbox: agent_inbox))
        }
      },
      'emitir_seguro_garantia.rb#recusada#1' => {
        espera: { motivo: 'emissao_recusada', slug: 'emitir_seguro_garantia' },
        dispara: lambda {
          minuta_na_conversa(cotacao_de_garantia(conversation, agent))
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia, entrega: turno_do_sim(conversation, agent_inbox: agent_inbox), proposta: 422)
        }
      },
      'emitir_seguro_garantia.rb#com_a_equipe#1' => {
        espera: { motivo: 'emissao_com_a_equipe', slug: 'emitir_seguro_garantia' },
        dispara: lambda {
          cotacao_de_garantia(conversation, agent, garantia: { pessoa: true })
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia)
        }
      },
      'emitir_seguro_garantia.rb#sem_os_dados#1' => {
        espera: { motivo: 'dados_da_emissao', slug: 'emitir_seguro_garantia', faltando: 'email' },
        dispara: lambda {
          cotacao_de_garantia(conversation, agent)
          garantia_por(:EmitirSeguroGarantia, aceite_da_garantia(email: 'sem-arroba'))
        }
      },
      # #3273 (T12): as recusas da cotação do Seguro Auto Justos, pelo `Bound` e com a Justos por WebMock. A `Falta` das
      # peças vira recusa por código literal, uma saída por motivo (T10 correção 2).
      'cotar_seguro_auto.rb#call#1' => {
        espera: { motivo: 'cotacao_auto_sem_conversa', slug: 'cotar_seguro_auto', conversa: '-' },
        dispara: -> { cotar_auto(pedido_completo_auto, entrega: nil) }
      },
      'cotar_seguro_auto.rb#call#2' => {
        espera: { motivo: 'turno_superado', slug: 'cotar_seguro_auto' },
        dispara: lambda {
          Autonomia::Agents::Fase2.ligar!(account)
          conversation.update!(additional_attributes: { Autonomia::Agents::Operate::ReplyJob::DEBOUNCE_KEY => { 'pending_message_id' => 78 } })
          cotar_auto(pedido_completo_auto)
        }
      },
      'cotar_seguro_auto.rb#recusar_falta#1' => {
        espera: { motivo: 'versao_fipe', slug: 'cotar_seguro_auto', faltando: 'versao_fipe' },
        dispara: lambda {
          versoes = [{ 'fipe_code' => '1', 'description' => 'Versão A', 'fipe_price' => 50_000 },
                     { 'fipe_code' => '2', 'description' => 'Versão B', 'fipe_price' => 60_000 }]
          cotar_auto(pedido_completo_auto, veiculo: veiculo_auto(fipes_info: versoes))
        }
      },
      'cotar_seguro_auto.rb#recusar_falta#2' => {
        espera: { motivo: 'zero_km', slug: 'cotar_seguro_auto', faltando: 'zero_km' },
        dispara: lambda {
          ano = Time.zone.today.year
          cotar_auto(pedido_completo_auto, veiculo: veiculo_auto(model_year: ano, manufacturing_year: ano))
        }
      },
      'cotar_seguro_auto.rb#recusar_falta#3' => {
        espera: { motivo: 'veiculo_nao_encontrado', slug: 'cotar_seguro_auto', faltando: 'placa' },
        dispara: -> { cotar_auto(pedido_completo_auto, veiculo: 404) }
      },
      'cotar_seguro_auto.rb#recusar_falta#4' => {
        espera: { motivo: 'veiculo_sem_fipe', slug: 'cotar_seguro_auto' },
        dispara: -> { cotar_auto(pedido_completo_auto, veiculo: veiculo_auto(fipes_info: [])) }
      },
      'cotar_seguro_auto.rb#recusar_falta#5' => {
        espera: { motivo: 'fora_do_perfil', slug: 'cotar_seguro_auto' },
        dispara: -> { cotar_auto(pedido_completo_auto(fora_do_perfil: 'aplicativo')) }
      },
      'cotar_seguro_auto.rb#recusar_falta_do_pedido#1' => {
        espera: { motivo: 'dados_da_cotacao_auto', slug: 'cotar_seguro_auto', faltando: 'cpf' },
        dispara: -> { cotar_auto(pedido_completo_auto(cpf: nil)) }
      },
      'cotar_seguro_auto.rb#recusar_falta_do_pedido#2' => {
        espera: { motivo: 'dados_do_segurado', slug: 'cotar_seguro_auto', faltando: 'nome,data_nascimento,sexo' },
        dispara: -> { cotar_auto(pedido_completo_auto, pessoa: 404) }
      },
      'cotar_seguro_auto.rb#recusar_falta_do_pedido#3' => {
        espera: { motivo: 'seguradora_anterior', slug: 'cotar_seguro_auto', faltando: 'seguradora_anterior_codigo' },
        dispara: -> { cotar_auto(pedido_completo_auto(ja_tem_seguro: true, classe_de_bonus: 3, seguradora_anterior_codigo: seguradora_ausente)) }
      },
      'cotar_seguro_auto.rb#recusar_falta_do_pedido#4' => {
        espera: { motivo: 'plano_auto_inexistente', slug: 'cotar_seguro_auto', faltando: 'manter_plano' },
        dispara: -> { cotar_auto(pedido_completo_auto(manter_plano: 'ajuste_9')) }
      },
      # #3273 (T13): as recusas da simulação e da escolha do plano sobre a última cotação de auto da conversa
      # (`LeituraDaCotacaoAuto`, uma saída por motivo); nenhuma chega à Justos.
      'leitura_da_cotacao_auto.rb#recusa_sem_cotacao_auto#1' => {
        espera: { motivo: 'sem_cotacao_auto', slug: 'simular_seguro_auto' },
        dispara: -> { depois_da_cotacao_auto(Autonomia::Agents::Tools::Native::SimularSeguroAuto, simulacao_auto) }
      },
      'leitura_da_cotacao_auto.rb#recusa_da_cotacao_vencida#1' => {
        espera: { motivo: 'cotacao_auto_vencida', slug: 'simular_seguro_auto' },
        dispara: lambda {
          cotacao_de_auto(expira_em: 1.hour.ago)
          depois_da_cotacao_auto(Autonomia::Agents::Tools::Native::SimularSeguroAuto, simulacao_auto)
        }
      },
      'leitura_da_cotacao_auto.rb#recusa_do_plano_inexistente#1' => {
        espera: { motivo: 'plano_auto_inexistente', slug: 'simular_seguro_auto', faltando: 'plano_base' },
        dispara: lambda {
          cotacao_de_auto
          depois_da_cotacao_auto(Autonomia::Agents::Tools::Native::SimularSeguroAuto, simulacao_auto('ajuste_9'))
        }
      },
      'escolher_plano_seguro_auto.rb#proposta_ja_gerada#1' => {
        espera: { motivo: 'proposta_ja_gerada', slug: 'escolher_plano_seguro_auto' },
        dispara: lambda {
          cotacao_de_auto(proposta: { 'estado' => 'gerada', 'plano' => 'completo' })
          depois_da_cotacao_auto(Autonomia::Agents::Tools::Native::EscolherPlanoSeguroAuto, { 'plano' => 'completo' })
        }
      },
      # #3273 (T14): as recusas da proposta do Seguro Auto Justos, uma saída por motivo; nenhuma chega ao convert.
      'recusas_da_proposta_auto.rb#sem_resumo_confirmado#1' => {
        espera: { motivo: 'resumo_nao_confirmado', slug: 'gerar_proposta_seguro_auto' },
        dispara: -> { depois_da_cotacao_auto(proposta_do_auto, proposta_auto(cliente_confirmou_resumo: false)) }
      },
      'recusas_da_proposta_auto.rb#parcelas_fora_da_faixa#1' => {
        espera: { motivo: 'parcelas_invalidas', slug: 'gerar_proposta_seguro_auto', faltando: 'parcelas' },
        dispara: lambda {
          cotacao_de_auto
          depois_da_cotacao_auto(proposta_do_auto, proposta_auto(parcelas: 11))
        }
      },
      'recusas_da_proposta_auto.rb#contato_invalido#1' => {
        espera: { motivo: 'dados_da_cotacao_auto', slug: 'gerar_proposta_seguro_auto', faltando: 'email' },
        dispara: lambda {
          cotacao_de_auto
          depois_da_cotacao_auto(proposta_do_auto, proposta_auto(email: 'sem-arroba'))
        }
      },
      'recusas_da_proposta_auto.rb#sem_codigo_ci#1' => {
        espera: { motivo: 'falta_codigo_ci', slug: 'gerar_proposta_seguro_auto', faltando: 'codigo_ci' },
        dispara: lambda {
          cotacao_de_auto.update!(condicoes: { 'renovacao' => true })
          depois_da_cotacao_auto(proposta_do_auto, proposta_auto)
        }
      },
      'recusas_da_proposta_auto.rb#ja_gerada#1' => {
        espera: { motivo: 'proposta_ja_gerada', slug: 'gerar_proposta_seguro_auto' },
        dispara: lambda {
          cotacao_de_auto(proposta: { 'chave' => 'outra', 'estado' => 'gerada', 'plano' => 'completo', 'parcelas' => 1 })
          depois_da_cotacao_auto(proposta_do_auto, proposta_auto)
        }
      },
      'recusas_da_proposta_auto.rb#convert_ja_tentado#1' => {
        espera: { motivo: 'proposta_auto_incerta', slug: 'gerar_proposta_seguro_auto' },
        dispara: lambda {
          cotacao_de_auto(proposta: { 'chave' => 'k', 'estado' => 'incerta', 'tentada_em' => Time.current.iso8601 })
          depois_da_cotacao_auto(proposta_do_auto, proposta_auto)
        }
      },
      'recusas_da_proposta_auto.rb#em_andamento#1' => {
        espera: { motivo: 'proposta_auto_em_andamento', slug: 'gerar_proposta_seguro_auto' },
        dispara: lambda {
          cotacao_de_auto(proposta: { 'chave' => 'k', 'estado' => 'reservada', 'tentada_em' => Time.current.iso8601 })
          depois_da_cotacao_auto(proposta_do_auto, proposta_auto)
        }
      },
      # T14 correção 3: a escolha do plano com a proposta deste carro incerta (pode ter saído).
      'escolher_plano_seguro_auto.rb#proposta_incerta#1' => {
        espera: { motivo: 'proposta_auto_incerta', slug: 'escolher_plano_seguro_auto' },
        dispara: lambda {
          cotacao_de_auto(proposta: { 'chave' => 'k', 'estado' => 'incerta', 'tentada_em' => Time.current.iso8601 })
          depois_da_cotacao_auto(Autonomia::Agents::Tools::Native::EscolherPlanoSeguroAuto, { 'plano' => 'completo' })
        }
      },
      # T14 correção 1: a escolha do plano com a proposta deste carro sendo gerada agora (reserva de outra chamada).
      'escolher_plano_seguro_auto.rb#proposta_em_curso#1' => {
        espera: { motivo: 'proposta_auto_em_andamento', slug: 'escolher_plano_seguro_auto' },
        dispara: lambda {
          cotacao_de_auto(proposta: { 'chave' => 'k', 'estado' => 'enviando', 'tentada_em' => Time.current.iso8601 })
          depois_da_cotacao_auto(Autonomia::Agents::Tools::Native::EscolherPlanoSeguroAuto, { 'plano' => 'completo' })
        }
      },
      # #3211: as recusas da cotação do Seguro Viagem, antes e depois da chamada à Universal.
      'cotar_seguro_viagem.rb#call#1' => {
        espera: { motivo: 'cotacao_sem_conversa', slug: 'cotar_seguro_viagem', conversa: '-' },
        dispara: -> { cotar_viagem(viagem, entrega: nil) }
      },
      'cotar_seguro_viagem.rb#call#2' => {
        espera: { motivo: 'pedido_invalido', slug: 'cotar_seguro_viagem', faltando: 'data_saida' },
        dispara: -> { cotar_viagem(viagem.merge(data_saida: '2020-01-01')) }
      },
      # #3223: o cliente escreveu de novo (a marca do debounce aponta para outra mensagem): o turno não posta e não cota.
      'cotar_seguro_viagem.rb#call#3' => {
        espera: { motivo: 'turno_superado', slug: 'cotar_seguro_viagem' },
        dispara: lambda {
          Autonomia::Agents::Fase2.ligar!(account)
          conversation.update!(additional_attributes: { Autonomia::Agents::Operate::ReplyJob::DEBOUNCE_KEY => { 'pending_message_id' => 78 } })
          cotar_viagem(viagem)
        }
      },
      'cotar_seguro_viagem.rb#call#4' => {
        espera: { motivo: 'destino_invalido', slug: 'cotar_seguro_viagem', faltando: 'destinos' },
        dispara: -> { cotar_viagem(viagem.merge(destinos: ['XX'])) }
      },
      'cotar_seguro_viagem.rb#sem_planos#1' => {
        espera: { motivo: 'idade_fora_do_limite', slug: 'cotar_seguro_viagem', faltando: 'idades' },
        dispara: -> { cotar_viagem(viagem.merge(idades: [70])) }
      },
      'cotar_seguro_viagem.rb#sem_planos#2' => {
        espera: { motivo: 'sem_plano', slug: 'cotar_seguro_viagem' },
        dispara: -> { cotar_viagem(viagem, cotacao: { 'idCotacao' => 'c-0', 'produtos' => [] }) }
      },
      # #3211: os detalhes da última cotação guardada.
      'detalhes_da_cotacao.rb#call#1' => {
        espera: { motivo: 'cotacao_sem_conversa', slug: 'detalhes_da_cotacao', conversa: '-' },
        dispara: -> { detalhar_cotacao(['P1'], entrega: nil) }
      },
      'detalhes_da_cotacao.rb#call#2' => {
        espera: { motivo: 'sem_cotacao', slug: 'detalhes_da_cotacao' },
        dispara: -> { detalhar_cotacao(['P1']) }
      },
      'detalhes_da_cotacao.rb#call#3' => {
        espera: { motivo: 'plano_inexistente', slug: 'detalhes_da_cotacao', faltando: 'codigos_dos_planos' },
        dispara: -> { detalhar_cotacao(['P9'], com_cotacao: true) }
      },
      # #3211: as recusas da proposta do Seguro Viagem; nenhuma chega à Universal.
      'gerar_proposta_seguro_viagem.rb#call#1' => {
        espera: { motivo: 'proposta_sem_conversa', slug: 'gerar_proposta_seguro_viagem', conversa: '-' },
        dispara: -> { propor_viagem(proposta_de_viagem, entrega: nil) }
      },
      # #3246b: o turno do aviso de pagamento não gera proposta (nada vai à Universal).
      'gerar_proposta_seguro_viagem.rb#recusa_no_turno_de_evento#1' => {
        espera: { motivo: 'proposta_turno_de_evento', slug: 'gerar_proposta_seguro_viagem' },
        dispara: lambda {
          evento = Autonomia::Agents::Tools::Delivery.new(conversation: conversation, agent_inbox: agent_inbox, evento: 'pagamento_confirmado',
                                                          marca_do_evento: 'viagem:1:1764158000:pagamento_confirmado')
          propor_viagem(proposta_de_viagem, entrega: evento)
        }
      },
      'gerar_proposta_seguro_viagem.rb#call#2' => {
        espera: { motivo: 'plano_inexistente', slug: 'gerar_proposta_seguro_viagem', faltando: 'codigo_do_plano' },
        dispara: -> { propor_viagem(proposta_de_viagem.merge(codigo_do_plano: 'P9')) }
      },
      'gerar_proposta_seguro_viagem.rb#recusa_da_cotacao#1' => {
        espera: { motivo: 'sem_cotacao', slug: 'gerar_proposta_seguro_viagem' },
        dispara: -> { propor_viagem(proposta_de_viagem, cotacao: nil) }
      },
      # #3247: o seguro desta viagem já foi pago (nesta cotação ou noutra da mesma viagem): nada vai à Universal.
      'gerar_proposta_seguro_viagem.rb#recusa_da_cotacao#2' => {
        espera: { motivo: 'proposta_ja_paga', slug: 'gerar_proposta_seguro_viagem' },
        dispara: lambda {
          allow(Autonomia::Agents::Tools::Native::SeguroViagem::PropostaPaga).to receive(:impedindo).and_return(true)
          propor_viagem(proposta_de_viagem)
        }
      },
      'gerar_proposta_seguro_viagem.rb#recusa_da_cotacao#3' => {
        espera: { motivo: 'recotar', slug: 'gerar_proposta_seguro_viagem' },
        dispara: -> { propor_viagem(proposta_de_viagem, cotacao: 2.days.ago) }
      },
      'gerar_proposta_seguro_viagem.rb#conferir_e_propor#1' => {
        espera: { motivo: 'pedido_invalido', slug: 'gerar_proposta_seguro_viagem', faltando: 'titular.cpf' },
        dispara: -> { propor_viagem(proposta_de_viagem(cpf: '5299822472')) }
      },
      'gerar_proposta_seguro_viagem.rb#conferir_e_propor#2' => {
        espera: { motivo: 'quantidade_de_viajantes', slug: 'gerar_proposta_seguro_viagem', faltando: 'demais_viajantes' },
        dispara: lambda {
          outro = { nome_completo: 'Ciclana de Teste', cpf: '11144477735', data_nascimento: '2014-07-01' }
          propor_viagem(proposta_de_viagem.merge(demais_viajantes: [outro]))
        }
      },
      'gerar_proposta_seguro_viagem.rb#conferir_e_propor#3' => {
        espera: { motivo: 'recotar', slug: 'gerar_proposta_seguro_viagem', faltando: 'idades' },
        dispara: -> { propor_viagem(proposta_de_viagem(data_nascimento: '1900-01-01')) }
      },
      'gerar_proposta_seguro_viagem.rb#buscar_endereco_e_propor#1' => {
        espera: { motivo: 'cep_nao_encontrado', slug: 'gerar_proposta_seguro_viagem', faltando: 'titular.cep' },
        dispara: -> { propor_viagem(proposta_de_viagem) }
      },
      # #3247: o pagamento gravado entre a primeira conferência e o lock da cotação (a varredura): recusa, sem POST.
      'gerar_proposta_seguro_viagem.rb#propor#1' => {
        espera: { motivo: 'proposta_ja_paga', slug: 'gerar_proposta_seguro_viagem' },
        dispara: lambda {
          allow(Autonomia::Agents::Tools::Native::SeguroViagem::PropostaPaga).to receive_messages(impedindo: false, paga?: true)
          propor_viagem(proposta_de_viagem, endereco: { 'cep' => '01310100', 'cidade' => 'São Paulo', 'uf' => 'SP' })
        }
      },
      # A espera pelo lock da cotação passou do tempo do banco: recusa nomeada, sem POST. Saiu do `propor` para o
      # `espera_do_lock` na correção 1 do #3268 (a marca das outras cotações canceladas antes do erro que sobe).
      'gerar_proposta_seguro_viagem.rb#espera_do_lock#1' => {
        espera: { motivo: 'proposta_em_andamento', slug: 'gerar_proposta_seguro_viagem' },
        dispara: lambda {
          allow(Autonomia::Agents::CotacaoDeViagem).to receive(:ultima_da_conversa).and_wrap_original do |original, *args|
            original.call(*args).tap { |guardada| allow(guardada).to receive(:lock!).and_raise(ActiveRecord::LockWaitTimeout) }
          end
          propor_viagem(proposta_de_viagem, endereco: { 'cep' => '01310100', 'cidade' => 'São Paulo', 'uf' => 'SP' })
        }
      },
      # #3263: a proposta nova numa cotação com carrinho, e o anterior aparece pago na Universal (o `pago_em` ainda não
      # gravado): nem cancela nem compra.
      'carrinho_anterior.rb#tratar#1' => {
        espera: { motivo: 'pagamento_do_anterior_em_aberto', slug: 'gerar_proposta_seguro_viagem' },
        dispara: lambda {
          stub_request(:get, "#{Autonomia::Seguradoras::Universal::Cliente.base_url}/v1/StatusPagamento/987654")
            .to_return(status: 200, body: { 'statusVoucher' => 'Ativo', 'statusPagamento' => 'Pago' }.to_json)
          anterior = { 'chave' => 'outra', 'codigo_carrinho' => 987_654, 'gerada_em' => Time.current.iso8601,
                       'link' => 'https://pagamento.universal-assistance.com/?IdCarrinho=YQ==' }
          propor_viagem(proposta_de_viagem, endereco: { 'cep' => '01310100', 'cidade' => 'São Paulo', 'uf' => 'SP' },
                                            proposta: anterior)
        }
      },
      # #3246: a situação do pagamento e a segunda via do voucher; o carrinho é sempre o da proposta guardada.
      'situacao_do_pagamento.rb#call#1' => {
        espera: { motivo: 'pagamento_sem_conversa', slug: 'situacao_do_pagamento', conversa: '-' },
        dispara: -> { pagamento_de_viagem(Autonomia::Agents::Tools::Native::SituacaoDoPagamento, entrega: nil) }
      },
      'situacao_do_pagamento.rb#call#2' => {
        espera: { motivo: 'sem_proposta', slug: 'situacao_do_pagamento' },
        dispara: -> { pagamento_de_viagem(Autonomia::Agents::Tools::Native::SituacaoDoPagamento, proposta: false) }
      },
      'segunda_via_do_voucher.rb#call#1' => {
        espera: { motivo: 'pagamento_sem_conversa', slug: 'segunda_via_do_voucher', conversa: '-' },
        dispara: -> { pagamento_de_viagem(Autonomia::Agents::Tools::Native::SegundaViaDoVoucher, entrega: nil) }
      },
      'segunda_via_do_voucher.rb#call#2' => {
        espera: { motivo: 'sem_proposta', slug: 'segunda_via_do_voucher' },
        dispara: -> { pagamento_de_viagem(Autonomia::Agents::Tools::Native::SegundaViaDoVoucher, proposta: false) }
      },
      'segunda_via_do_voucher.rb#conferir#1' => {
        espera: { motivo: 'pagamento_cancelado', slug: 'segunda_via_do_voucher' },
        dispara: -> { pagamento_de_viagem(Autonomia::Agents::Tools::Native::SegundaViaDoVoucher, status: 'Cancelado') }
      },
      'segunda_via_do_voucher.rb#conferir#2' => {
        espera: { motivo: 'pagamento_pendente', slug: 'segunda_via_do_voucher' },
        dispara: -> { pagamento_de_viagem(Autonomia::Agents::Tools::Native::SegundaViaDoVoucher, status: 'Aguardando Pagamento') }
      },
      # #3249: as coberturas pelo catálogo, sem cotar; o nome que o catálogo não tem é recusado com os que existem.
      'coberturas_dos_planos.rb#fora_do_catalogo#1' => {
        espera: { motivo: 'plano_fora_do_catalogo', slug: 'coberturas_dos_planos', faltando: 'planos' },
        dispara: -> { coberturas_de_viagem(['Platinum']) }
      }
    }
  end

  # #3249: as coberturas pelo `Bound`, com o acesso conferido e a Universal respondendo pelo catálogo internacional.
  def coberturas_de_viagem(planos)
    Autonomia::Agents::AcessoDaSeguradora.create!(account: account, agent: agent, login: 'corretor.teste',
                                                  senha: 's3nha-teste', estado: 'ok')
    stub_request(:get, "#{Autonomia::Seguradoras::Universal::Cliente.base_url}/v1/beneficios")
      .with(query: hash_including('nacional' => 'false'))
      .to_return(status: 200, body: file_fixture('../universal/beneficios_internacional.json').read)
    bound_para(Autonomia::Agents::Tools::Native::CoberturasDosPlanos)
      .execute({ 'name' => 'coberturas_dos_planos', 'arguments' => { planos: planos, nacional: false }.to_json },
               delivery: delivery)
  end

  # #3246: a ferramenta do pagamento pelo `Bound`, com o acesso conferido e, com `proposta`, a cotação com o carrinho
  # 987654 guardado. A Universal responde `status` no StatusPagamento.
  def pagamento_de_viagem(ferramenta, entrega: delivery, proposta: true, status: 'Pago')
    Autonomia::Agents::AcessoDaSeguradora.create!(account: account, agent: agent, login: 'corretor.teste',
                                                  senha: 's3nha-teste', estado: 'ok')
    guardar_cotacao_de_viagem(Time.current).update!(proposta: { 'codigo_carrinho' => 987_654 }) if proposta
    stub_request(:get, "#{Autonomia::Seguradoras::Universal::Cliente.base_url}/v1/StatusPagamento/987654")
      .to_return(status: 200, body: { 'statusPagamento' => status }.to_json)
    bound_para(ferramenta).execute({ 'name' => ferramenta.slug, 'arguments' => '{}' }, delivery: entrega)
  end

  # #3273 (T12): a cotação do Seguro Auto pelo `Bound`, com o acesso à Justos conferido e a Justos por WebMock
  # (`JustosCotacaoAuto`; `respostas` troca a do veículo ou a da pessoa).
  def cotar_auto(argumentos, entrega: delivery, **respostas)
    acesso_justos(agent)
    with_modified_env(JUSTOS_TOKEN_URL: JustosCotacaoAuto::TOKEN_URL, JUSTOS_PDF_COTACAO_URL: JustosCotacaoAuto::PDF_URL) do
      stub_justos(**respostas)
      bound_para(Autonomia::Agents::Tools::Native::CotarSeguroAuto)
        .execute({ 'name' => 'cotar_seguro_auto', 'arguments' => argumentos.to_json }, delivery: entrega)
    end
  end

  def veiculo_auto(**troca)
    justos_fixture('veiculo_placa').merge(troca.transform_keys(&:to_s))
  end

  # #3273 (T13): uma cotação de auto deste agente na conversa, sem dado pessoal, para a simulação, a escolha do plano e
  # a proposta (T14: o plano parcela até 10 vezes).
  def cotacao_de_auto(expira_em: 1.day.from_now, proposta: nil)
    precos = { 'faixas' => [{ 'de' => 1, 'ate' => 10, 'total' => '1000.00', 'parcela' => '100.00' }], 'max_parcelas' => 10 }
    plano = { 'chave' => 'completo', 'nome' => 'Completo', 'selecao' => { 'roubo-e-furto' => 'theft-total-loss' }, 'precos' => precos }
    Autonomia::Agents::CotacaoDeAuto.create!(account: account, conversation: conversation, agent: agent, quote_id: JustosCotacaoAuto::QUOTE_ID,
                                             chave_do_pedido: 'pedido-teste', expira_em: expira_em, planos: [plano], proposta: proposta)
  end

  def simulacao_auto(plano_base = 'completo')
    { 'plano_base' => plano_base, 'coberturas' => { 'carro_reserva' => '30' } }
  end

  # #3273 (T14): a proposta com os dados de contato fictícios e o resumo confirmado.
  def proposta_auto(**troca)
    { 'plano' => 'completo', 'parcelas' => 1, 'email' => 'cliente@exemplo.test', 'telefone' => '31999990000',
      'inicio_vigencia' => nil, 'cliente_confirmou_resumo' => true }.merge(troca.transform_keys(&:to_s))
  end

  def proposta_do_auto
    Autonomia::Agents::Tools::Native::GerarPropostaSeguroAuto
  end

  # A simulação, a escolha do plano ou a proposta pelo `Bound`, com o acesso à Justos conferido (nenhum gatilho chega à
  # Justos).
  def depois_da_cotacao_auto(ferramenta, argumentos, entrega: delivery)
    acesso_justos(agent)
    bound_para(ferramenta).execute({ 'name' => ferramenta.slug, 'arguments' => argumentos.to_json }, delivery: entrega)
  end

  # #3211: a cotação do Seguro Viagem pelo `Bound`, com o acesso conferido e a Universal respondendo pela fixture.
  def cotar_viagem(argumentos, entrega: delivery, cotacao: nil)
    Autonomia::Agents::AcessoDaSeguradora.create!(account: account, agent: agent, login: 'corretor.teste',
                                                  senha: 's3nha-teste', estado: 'ok')
    url = Autonomia::Seguradoras::Universal::Cliente.base_url
    stub_request(:get, "#{url}/v1/destinos").to_return(status: 200, body: file_fixture('../universal/destinos.json').read)
    corpo = cotacao ? cotacao.to_json : file_fixture('../universal/cotacao.json').read
    stub_request(:post, "#{url}/v1/Cotacao").to_return(status: 200, body: corpo)
    bound_para(Autonomia::Agents::Tools::Native::CotarSeguroViagem)
      .execute({ 'name' => 'cotar_seguro_viagem', 'arguments' => argumentos.to_json }, delivery: entrega)
  end

  # #3211: os detalhes pelo `Bound`; `com_cotacao` guarda antes uma cotação mínima na conversa.
  def detalhar_cotacao(codigos, entrega: delivery, com_cotacao: false)
    if com_cotacao
      Autonomia::Agents::CotacaoDeViagem.create!(account: account, conversation: conversation, agent: agent,
                                                 id_cotacao: 'c-1', pedido: { 'idades' => [45] },
                                                 planos: [{ 'codigo' => 'P1', 'nome' => 'Plano', 'faixas' => [] }])
    end
    bound_para(Autonomia::Agents::Tools::Native::DetalhesDaCotacao)
      .execute({ 'name' => 'detalhes_da_cotacao', 'arguments' => { codigos_dos_planos: codigos }.to_json }, delivery: entrega)
  end

  # #3211: a proposta pelo `Bound`, com o acesso conferido e, quando `cotacao` é um instante, a cotação de um viajante
  # de 45 anos criada nele. Sem `endereco`, o endereço pelo CEP não sai (`buscar` nil). Com `proposta`, a cotação já tem
  # essa proposta guardada (#3263).
  def propor_viagem(argumentos, entrega: delivery, cotacao: Time.current, endereco: nil, proposta: nil)
    Autonomia::Agents::AcessoDaSeguradora.create!(account: account, agent: agent, login: 'corretor.teste',
                                                  senha: 's3nha-teste', estado: 'ok')
    guardada = guardar_cotacao_de_viagem(cotacao) if cotacao
    guardada.update!(proposta: proposta) if guardada && proposta
    allow(Autonomia::Agents::Tools::Native::SeguroViagem::EnderecoDoCep).to receive(:buscar).and_return(endereco)
    bound_para(Autonomia::Agents::Tools::Native::GerarPropostaSeguroViagem)
      .execute({ 'name' => 'gerar_proposta_seguro_viagem', 'arguments' => argumentos.to_json }, delivery: entrega)
  end

  def guardar_cotacao_de_viagem(criada_em)
    plano = { 'codigo' => 'P1', 'nome' => 'Plano', 'preco_total' => '100.0', 'idade_minima' => 0, 'idade_maxima' => 99,
              'faixas' => [{ 'de' => 0, 'ate' => 99, 'valor' => '100.0' }] }
    Autonomia::Agents::CotacaoDeViagem.create!(account: account, conversation: conversation, agent: agent,
                                               id_cotacao: 'c-1', planos: [plano], created_at: criada_em,
                                               pedido: { 'data_saida' => viagem[:data_saida], 'idades' => [45] })
  end

  # Dados fictícios (o CPF tem dígito verificador válido); o titular tem 45 anos na saída de `viagem`.
  def proposta_de_viagem(**troca)
    nascimento = (Date.iso8601(viagem[:data_saida]) << ((45 * 12) + 6)).iso8601
    titular = { nome_completo: 'Fulano de Teste', cpf: '52998224725', data_nascimento: nascimento,
                email: 'fulano@exemplo.test', telefone: '11987654321', cep: '01310100', numero: '1000', complemento: nil }
    { codigo_do_plano: 'P1', titular: titular.merge(troca), demais_viajantes: [],
      contato_de_emergencia: { nome: 'Beltrana de Teste', telefone: '11912345678' } }
  end

  def viagem
    saida = Time.zone.today + 30
    { destinos: ['PT'], data_saida: saida.iso8601, data_retorno: (saida + 4).iso8601, idades: [45], motivo: nil }
  end

  VarreduraDeRecusas.saidas.each do |saida|
    it "registra a saída #{saida.id} (#{saida.arquivo}:#{saida.linha})" do
      gatilho = gatilhos.fetch(saida.id) do
        raise "saída nova sem gatilho: #{saida}. Uma saída de recusa só entra com o exemplo que prova o registro."
      end

      instance_exec(&gatilho[:dispara])

      expect(linhas.size).to eq(1), "esperava 1 linha de recusa, saiu #{linhas.size}: #{linhas.inspect}"
      expect(linhas.first).to match(padrao(**gatilho[:espera]))
    end
  end

  it 'nao tem gatilho para saida que nao existe mais' do
    expect(gatilhos.keys - VarreduraDeRecusas.saidas.map(&:id)).to be_empty
  end

  it 'todo motivo do catalogo e esperado por algum gatilho' do
    esperados = gatilhos.values.map { |gatilho| gatilho[:espera][:motivo] }.uniq

    expect(described_class::MOTIVOS.keys - esperados).to be_empty
    expect(esperados - described_class::MOTIVOS.keys).to be_empty
  end

  it 'nao registra quando o start submeteu de verdade' do
    rodar_job(build_async_tool(handle: { 'quote_id' => 'cot-1' }))

    expect(linhas).to be_empty
  end

  # O registro é cortesia sobre um caminho que já deu errado: se ele falhar, a recusa continua seguindo (o handle
  # é gravado e o `poll` a devolve como evento).
  it 'nao derruba a execucao quando o registro do envio falha' do
    allow(described_class).to receive(:registrar).and_raise(IOError, 'disco cheio')
    recusada = build_async_tool(handle: { 'recusa' => 'faltam_dados', 'faltando' => ['x'] })

    run = run_promovida(register_async_tool(recusada))
    expect { Autonomia::Agents::Tools::AsyncRunJob.new.perform(run.id, 0) }.not_to raise_error

    expect(run.reload.handle).to include('recusa' => 'faltam_dados')
  end
end
