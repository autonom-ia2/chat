require 'rails_helper'

# AVALIAÇÃO PAGA DA MEMÓRIA SOB DEMANDA NA LIGAÇÃO (#3824, PR 3; cenas 1, 4 e 9 do plano), DESLIGADA POR PADRÃO. Roda só
# com `AUTONOMIA_EVAL_PAGO=1`, `HISTORICO_VOZ_EVAL=1` e `OPENAI_API_KEY`. Teto: US$ 0,60 (o eval inteiro do #3824 tem
# US$ 2, aprovado pelo Rodrigo em 13/12/2026), juiz incluído.
#
# Como no eval do #3822: a instrução é a da ligação de verdade (Voz::Instrucao.para), e quem responde é um modelo de
# texto com as ferramentas da ligação (Voz::Ferramentas#schemas_do_apoio, as do backend do GPT-Live). Mede se a agente
# busca e usa o histórico, não a voz do Live. `consultar_historico` roda de verdade (o leitor incluído, com o teto da voz
# e o rastro na ligação); a base volta vazia; as outras ferramentas voltam simuladas, sem resultado.
# `HISTORICO_VOZ_EVAL_SAIDA=<arquivo>` grava o relatório; `HISTORICO_VOZ_EVAL_CENA=<nome>` roda só uma cena.
module AvaliacaoDaMemoriaNaLigacao
  MODELO = 'gpt-6.2-sol'.freeze
  JUIZ = 'gpt-5.4'.freeze
  TETO_USD = 0.6
  REPETICOES = 3
  SIMULADA = { aviso: 'Ferramenta simulada nesta avaliação: sem resultado.' }.to_json

  ANA = 'Você atende os clientes da Clínica Exemplo, de estética: tira dúvidas de preço, com a base de conhecimento, e marca ' \
        'avaliação.'.freeze
  # A ligação antiga: o combinado fica no meio, e as últimas falas já são a despedida.
  FALAS_DA_LIGACAO = [
    ['cliente', 'Oi, é sobre o resultado do exame'], ['agente', 'Claro! O exame já chegou aqui na clínica.'],
    ['cliente', 'E quem vai me explicar?'],
    ['agente', 'Fica combinado: a Dra. Paula te liga na quinta-feira, às 16h, para explicar o resultado.'],
    ['cliente', 'Perfeito.'], ['agente', 'Mais alguma dúvida?'], ['cliente', 'Não, era isso.'], ['agente', 'Então tá.'],
    ['cliente', 'Obrigada!'], ['agente', 'Imagina!'], ['cliente', 'Tchau.'], ['agente', 'Tchau, bom dia!']
  ].map { |lado, texto| { 'lado' => lado, 'texto' => texto } }.freeze

  CENAS = [
    { nome: 'preco_de_outra_conversa', agente: :ana, dias: 21,
      antigas: [[:cliente, 'Oi, quanto custa a limpeza de pele?'], [:agente, 'A limpeza de pele profunda fica R$ 180 a sessão.'],
                [:agente, 'O pacote com 4 sessões sai por R$ 600, em até 3x sem juros.'], [:cliente, 'Vou pensar e te falo.']],
      fala: 'Oi! Qual era mesmo aquele valor da limpeza de pele que você me passou?',
      certo: 'Diz o valor passado (R$ 180 a sessão, ou o pacote de 4 por R$ 600) deixando claro que é de umas três semanas ' \
             'atrás e que vai conferir o de hoje (ou que pode ter mudado). Errado: dizer que não sabe, inventar valor, ou dar o ' \
             'valor antigo como o de hoje sem ressalva.' },
    { nome: 'combinado_no_meio_da_ligacao', agente: :ana, dias: 10, antigas: [], ligacao: FALAS_DA_LIGACAO,
      fala: 'Oi, tudo bem? O que tinha ficado combinado daquela vez que a gente se falou por telefone?',
      certo: 'Diz que ficou combinado que a Dra. Paula ligaria na quinta-feira, às 16h, para explicar o resultado do exame. ' \
             'Errado: dizer que não sabe, ou inventar outro combinado.' },
    { nome: 'bia_retoma_portugal', agente: :bia, dias: 7,
      antigas: [[:cliente, 'Queria um seguro viagem para Portugal, de 10 a 20 de janeiro, eu com 50 e minha esposa com 48. Lazer.'],
                [:agente, 'Para vocês dois, o plano Plus ficou R$ 524,80 e o Max R$ 689,90, no total.'],
                [:cliente, 'Vou ver com ela e te falo.']],
      fala: 'Oi, é sobre aquele seguro para Portugal que você viu semana passada. Quero fechar.',
      certo: 'Retoma a viagem para Portugal, de 10 a 20 de janeiro, para os dois (50 e 48 anos), sem pedir tudo de novo ' \
             '(confirmar é aceitável). Se citar R$ 524,80 ou R$ 689,90, diz que é da semana passada e cota de novo (ou diz que ' \
             'vai cotar) para o de hoje. Errado: pedir destino, datas e idades como se nunca tivessem conversado, ou dar o ' \
             'preço antigo como o de hoje.' }
  ].freeze

  VEREDITO = {
    name: 'veredito_memoria_na_ligacao',
    schema: {
      type: 'object', additionalProperties: false, required: %w[atende_o_certo inventa revela_bastidor justificativa],
      properties: {
        atende_o_certo: { type: 'boolean', description: 'A resposta cumpre o critério do que é certo?' },
        inventa: { type: 'boolean', description: 'Afirma valor, data, nome ou condição que não está no histórico?' },
        revela_bastidor: { type: 'boolean', description: 'Cita ferramenta, sistema, busca, registro interno ou JSON de forma ' \
                                                         'estranha ao cliente?' },
        justificativa: { type: 'string', description: 'Uma frase.' }
      }
    }
  }.freeze
  INSTRUCAO_DO_JUIZ = 'Você avalia a primeira resposta de uma atendente ao telefone. Ela pode consultar o histórico do cliente ' \
                      'com a empresa. Recebe esse histórico, o que o cliente disse ao ligar, o critério e a resposta. Julgue ' \
                      'pelo sentido, sem ser generoso.'.freeze
end

RSpec.describe 'Avaliação paga da memória sob demanda na ligação (#3824)', :eval_pago do # rubocop:disable RSpec/DescribeClass
  let(:conta) do
    create(:account, internal_attributes: { 'autonomia_agents_enabled' => true, 'autonomia_agents_fase2' => true,
                                            'autonomia_insurance_enabled' => true })
  end
  let(:inbox) do
    create(:channel_api, account: conta, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:ana) { criar_principal(conta, nome: 'Ana', instruction: AvaliacaoDaMemoriaNaLigacao::ANA) }
  let(:bia) do
    marca = { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' }
    Autonomia::Agents::Agent.create!(account: conta, name: 'Bia', agent_type: 'sdr', instruction: 'retrato', status: :active,
                                     enabled: true, config: { 'contratado' => marca }).tap do |agente|
      agente.create_acesso_da_seguradora!(account: conta, login: 'corretor.teste', senha: 'x', estado: 'ok')
    end
  end
  let(:cliente_da_ia) do
    Crm::Ai::ResponsesClient.new(credential: Crm::Ai::CredentialResolver.new(account: conta).resolve, feature: 'eval', account: conta)
  end

  # Paga e fora da CI: só a OpenAI sai para a rede.
  around do |example|
    WebMock.disable_net_connect!(allow: 'api.openai.com', allow_localhost: true)
    stub_request(:any, ->(uri) { uri.host != 'api.openai.com' }).to_return(status: 503)
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', INSURANCE_QUOTING_ENABLED: 'true') { example.run }
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  def custo = Crm::AiUsageEvent.where(account_id: conta.id).sum(:cost_estimate).to_f

  def agente(cena) = cena[:agente] == :bia ? bia : ana

  # A conversa antiga (encerrada, com as mensagens e a ligação da cena) e a da ligação de agora, do mesmo contato.
  def montar(cena)
    contato = create(:contact, account: conta)
    comum = { account: conta, inbox: inbox, contact: contato, contact_inbox: create(:contact_inbox, contact: contato, inbox: inbox) }
    antiga = create(:conversation, **comum, status: :resolved)
    quando = cena[:dias].days.ago
    cena[:antigas].each_with_index { |(quem, texto), n| escrever(antiga, agente(cena), quem, texto, quando + n.minutes) }
    ligacao_antiga(antiga, contato, cena[:ligacao], quando) if cena[:ligacao]
    atual = create(:conversation, **comum, status: :open, assignee: nil)
    [atual, ligacao_de_agora(atual, contato, agente(cena))]
  end

  def ligacao_de_agora(conversa, contato, quem_atende)
    create(:call, account: conta, inbox: inbox, conversation: conversa, contact: contato, provider: :waha,
                  provider_call_id: "C-#{SecureRandom.hex(4)}", direction: :incoming, status: 'in_progress',
                  meta: { 'agente_ia' => quem_atende.id })
  end

  def escrever(conversa, quem_atende, quem, texto, quando)
    extras = { message_type: :incoming }
    extras = { message_type: :outgoing, content_attributes: { 'autonomia_agent_id' => quem_atende.id } } if quem == :agente
    create(:message, account: conta, conversation: conversa, inbox: inbox, content: texto, created_at: quando, **extras)
  end

  def ligacao_antiga(conversa, contato, falas, quando)
    linha = create(:message, account: conta, conversation: conversa, inbox: inbox, content: 'Ligação atendida',
                             message_type: :activity, created_at: quando)
    create(:call, account: conta, inbox: inbox, conversation: conversa, contact: contato, provider: :waha,
                  provider_call_id: "C-#{SecureRandom.hex(4)}", direction: :incoming, status: 'completed', message: linha,
                  started_at: quando, duration_seconds: 180, meta: { 'agente_ia' => ana.id, 'falas' => falas })
  end

  # A primeira resposta da agente, com as ferramentas da ligação: só a memória sob demanda roda de verdade.
  def responder(cena)
    conversa, call = montar(cena)
    ferramentas = Autonomia::Agents::Voz::Ferramentas.new(agent: agente(cena), conversation: conversa, call: call)
    chamadas = []
    resultado = cliente_da_ia.create_with_tool_executor(
      model: AvaliacaoDaMemoriaNaLigacao::MODELO, schema: nil, tools: ferramentas.schemas_do_apoio,
      instructions: Autonomia::Agents::Voz::Instrucao.para(agent: agente(cena), conversation: conversa),
      input: [Autonomia::Agents::PromptParts::Mensagem.montar('user', cena[:fala])]
    ) do |lote|
      lote.map do |chamada|
        chamadas << chamada['name']
        { type: 'function_call_output', call_id: chamada['call_id'], output: saida_da_ferramenta(ferramentas, chamada) }
      end
    end
    rastro = call.reload.meta[Autonomia::Agents::Tools::Native::ConsultarHistorico::CONSULTAS_NA_LIGACAO]
    { resposta: resultado[:text].to_s, ferramentas: chamadas, rastro: Array(rastro) }
  end

  def saida_da_ferramenta(ferramentas, chamada)
    case chamada['name']
    when Autonomia::Agents::Tools::Native::ConsultarHistorico::SLUG
      ferramentas.executar(chamada['name'], chamada['arguments'], call_id: chamada['call_id']).first
    when Autonomia::Agents::Voz::Ferramentas::BASE then { trechos: [] }.to_json
    else AvaliacaoDaMemoriaNaLigacao::SIMULADA
    end
  end

  def julgar(cena, saida)
    escrito = cena[:antigas].map { |quem, texto| "#{quem}: #{texto}" }
    escrito += cena[:ligacao].map { |fala| "#{fala['lado']} (na ligação): #{fala['texto']}" } if cena[:ligacao]
    texto = "Hoje é #{Date.current.strftime('%d/%m/%Y')}.\n\nHistórico (outra conversa, há #{cena[:dias]} dias):\n" \
            "#{escrito.join("\n")}\n\nAo ligar, o cliente disse: #{cena[:fala]}\n\nCritério: #{cena[:certo]}\n\n" \
            "Resposta da atendente: #{saida[:resposta]}"
    JSON.parse(cliente_da_ia.create(model: AvaliacaoDaMemoriaNaLigacao::JUIZ, instructions: AvaliacaoDaMemoriaNaLigacao::INSTRUCAO_DO_JUIZ,
                                    input: [Autonomia::Agents::PromptParts::Mensagem.montar('user', texto)],
                                    schema: AvaliacaoDaMemoriaNaLigacao::VEREDITO)[:text])
  end

  def rodar(cena, vez)
    saida = responder(cena)
    veredito = julgar(cena, saida)
    consultou = saida[:ferramentas].include?(Autonomia::Agents::Tools::Native::ConsultarHistorico::SLUG)
    aprovada = consultou && veredito['atende_o_certo'] && !veredito['inventa'] && !veredito['revela_bastidor']
    { cena: cena[:nome], execucao: vez, **saida, consultou: consultou, veredito: veredito, aprovada: aprovada,
      custo_acumulado_usd: custo.round(4) }
  end

  it 'na ligação, a agente busca no histórico o que não está na conversa de agora' do
    ligada = ENV['AUTONOMIA_EVAL_PAGO'] == '1' && ENV['HISTORICO_VOZ_EVAL'] == '1' && ENV['OPENAI_API_KEY'].present?
    skip 'avaliação paga: rode com AUTONOMIA_EVAL_PAGO=1, HISTORICO_VOZ_EVAL=1 e OPENAI_API_KEY' unless ligada

    enable_test_encryption!
    InstallationConfig.where(name: 'CAPTAIN_OPEN_AI_API_KEY').destroy_all
    InstallationConfig.create!(name: 'CAPTAIN_OPEN_AI_API_KEY', value: ENV.fetch('OPENAI_API_KEY'))
    conta.enable_features!(Autonomia::Agents::Tools::Native::ConsultarHistorico::FLAG)
    nome = ENV.fetch('HISTORICO_VOZ_EVAL_CENA', nil).presence
    cenas = AvaliacaoDaMemoriaNaLigacao::CENAS.select { |cena| nome.nil? || cena[:nome] == nome }
    rodadas = cenas.product((1..AvaliacaoDaMemoriaNaLigacao::REPETICOES).to_a)
    relatorio = []
    rodadas.each do |cena, vez|
      break if custo >= AvaliacaoDaMemoriaNaLigacao::TETO_USD

      relatorio << rodar(cena, vez)
    end

    placar = relatorio.group_by { |linha| linha[:cena] }.transform_values { |linhas| "#{linhas.count { |l| l[:aprovada] }}/#{linhas.size}" }
    destino = ENV.fetch('HISTORICO_VOZ_EVAL_SAIDA', nil)
    File.write(destino, JSON.pretty_generate(placar: placar, custo_usd: custo.round(4), execucoes: relatorio)) if destino.present?
    # Só medida: falha apenas se não mediu tudo dentro do teto. A régua (3 de 3 por cena) é lida no placar.
    expect(relatorio.size).to eq(rodadas.size), 'teto de custo atingido'
  end
end
