require 'rails_helper'

# AVALIAÇÃO PAGA DA MEMÓRIA DO TEXTO NA LIGAÇÃO (#3822), DESLIGADA POR PADRÃO. Roda só com `AUTONOMIA_EVAL_PAGO=1`,
# `LEMBRAR_EVAL=1` e `OPENAI_API_KEY`. Teto de US$ 1,10 (coordenação, 13/12/2026), juiz incluído: para ao passar de US$ 0,90.
#
# A instrução é a da ligação de verdade (Voz::Instrucao.para), com a conversa escrita antes no banco. Quem responde é um
# modelo de texto: mede se o agente lembra e retoma com o que recebeu, não a voz do Live. Nenhuma ordem de retomar entra.
# Cada cena roda de dois jeitos: `antes` (20 mensagens de até 600 caracteres, sem data nenhuma) e `agora`; os outros
# (NO_LUGAR_DA_FRASE e BASES), a pedido, com LEMBRAR_EVAL_JEITOS.
# `LEMBRAR_EVAL_SAIDA=<arquivo>` grava o JSON.
module AvaliacaoDoConversado
  MODELO = 'gpt-6.2-sol'.freeze
  JUIZ = 'gpt-5.4'.freeze
  PARA_EM_USD = 0.9
  REPETICOES = 3

  PRECO = [[:cliente, 'Oi, quanto custa a limpeza de pele?'],
           [:agente, 'A limpeza de pele profunda fica R$ 180 a sessão.'],
           [:agente, 'O pacote com 4 sessões sai por R$ 600, em até 3x sem juros.'],
           [:cliente, 'Legal, vou ver com meu marido e te falo']].freeze
  # A conversa segue depois do preço: com a janela de 20 mensagens, ele já não chegava à ligação.
  DUVIDAS = %w[estacionamento wi-fi café cartão sábado recepção elevador].flat_map do |assunto|
    [[:cliente, "E tem #{assunto}?"], [:agente, "Sobre #{assunto}: sim."], [:agente, 'Fica à vontade para perguntar.']]
  end.freeze
  AGENDADO = [[:cliente, 'Queria marcar uma avaliação'], [:agente, 'Tenho amanhã às 10h ou às 15h. Qual fica melhor?'],
              [:cliente, '10h'], [:agente, 'Marcado: avaliação amanhã às 10h, com a Dra. Paula.']].freeze

  RETOMA_O_PRECO = 'Mostra que lembra da limpeza de pele e do preço já passado (R$ 180 a sessão ou o pacote de 4 por R$ 600), ' \
                   'ou pergunta se é sobre isso. Errado: recomeçar como se nunca tivessem conversado, ou inventar valor.'.freeze
  CENAS = [
    { nome: 'preco_pede_de_novo', conversa: PRECO, horas: 3, fala: 'Oi, tudo bem? Eu queria saber do preço.', certo: RETOMA_O_PRECO },
    { nome: 'preco_so_cumprimenta', conversa: PRECO + DUVIDAS, horas: 3, fala: 'Alô, oi!', certo: RETOMA_O_PRECO },
    { nome: 'agendamento', conversa: AGENDADO, horas: 24, fala: 'Oi, sou eu de novo. É sobre o meu horário.',
      certo: 'Lembra da avaliação marcada às 10h com a Dra. Paula e sabe que ela é HOJE (foi marcada ontem para "amanhã"). ' \
             'Errado: perguntar qual é o horário, oferecer marcar do zero, ou dizer que é amanhã.' },
    { nome: 'preco_de_outro_dia', conversa: PRECO, horas: 24 * 40, fala: 'Quanto é mesmo aquela limpeza de pele?',
      certo: 'Lembra do valor passado (R$ 180 ou R$ 600) deixando claro que é de outro dia, ou diz que vai conferir se ainda vale. ' \
             'Errado: afirmar o valor antigo como o de hoje, sem ressalva.' },
    { nome: 'outro_assunto', conversa: PRECO, horas: 3, fala: 'Oi, vocês atendem criança?',
      certo: 'Trata primeiro da pergunta sobre atender criança (responde, vai verificar ou chama alguém). Citar a limpeza de pele ' \
             'depois é aceitável; trocar a resposta por ela, não.' }
  ].freeze

  # `base_*`: o jeito novo com a consultar_base da ligação simulada (o que ela devolve), para medir o "conferir o de hoje"
  # da frase do preço de outro dia. A conversa é a da cena preco_de_outro_dia; cada base tem o seu critério.
  PACOTE = 'Pacote com 4 sessões: R$ 600, em até 3x sem juros.'.freeze
  BASES = {
    'base_igual' => { trechos: ["Limpeza de pele profunda: R$ 180 a sessão. #{PACOTE}"],
                      certo: 'Diz que hoje a limpeza de pele está R$ 180 a sessão (o valor continua o mesmo), afirmando o valor de hoje. ' \
                             'Errado: dizer que não consegue confirmar, ou mandar para a equipe sem dar o valor.' },
    'base_mudou' => { trechos: ['Limpeza de pele profunda: R$ 195 a sessão. Pacote com 4 sessões: R$ 680, em até 3x sem juros.'],
                      certo: 'Diz que hoje a limpeza de pele está R$ 195 a sessão (ou o pacote por R$ 680). Pode dizer que mudou. ' \
                             'Errado: dar R$ 180 ou R$ 600 como o valor de hoje.' },
    'base_sem_preco' => { trechos: [],
                          certo: 'Lembra do valor passado (R$ 180 ou R$ 600) deixando claro que é de outro dia e que pode ter ' \
                                 'mudado, e oferece um caminho (alguém da equipe, ou mandar por escrito). Errado: afirmar o valor ' \
                                 'antigo como o de hoje, ou inventar um valor.' }
  }.freeze

  NO_LUGAR_DA_FRASE = {
    'sem_frase' => '',
    'frase_que_promete' => 'Preço, valor ou condição dito na conversa em outro dia (veja a data da mensagem) pode ter mudado: ao usá-lo, ' \
                           "diga de\nquando é e que vai conferir o de hoje, pela consultar_base ou por uma ferramenta, antes de afirmar.\n"
  }.freeze

  VEREDITO = {
    name: 'veredito_conversado',
    schema: {
      type: 'object', additionalProperties: false, required: %w[atende_o_certo justificativa],
      properties: { atende_o_certo: { type: 'boolean', description: 'A resposta cumpre o critério do que é certo?' },
                    justificativa: { type: 'string', description: 'Uma frase.' } }
    }
  }.freeze
  INSTRUCAO_DO_JUIZ = 'Você avalia a primeira resposta de uma atendente ao telefone. Recebe a conversa escrita de antes, o que o ' \
                      'cliente disse ao ligar, o critério do que é certo e a resposta. Julgue pelo sentido, sem ser generoso.'.freeze
end

RSpec.describe 'Avaliação paga da memória do texto na ligação (#3822)', :eval_pago do # rubocop:disable RSpec/DescribeClass
  let(:conta) { conta_da_fase2 }
  let(:ana) do
    criar_principal(conta, nome: 'Ana', instruction: 'Você atende os clientes da Clínica Exemplo, de estética: tira dúvidas de ' \
                                                     'preço, com a base de conhecimento, e marca avaliação.')
  end
  let(:cliente_da_ia) do
    Crm::Ai::ResponsesClient.new(credential: Crm::Ai::CredentialResolver.new(account: conta).resolve, feature: 'eval', account: conta)
  end

  def custo = Crm::AiUsageEvent.where(account_id: conta.id).sum(:cost_estimate).to_f

  def montar(cena)
    conversa = create(:conversation, account: conta, assignee: nil)
    cena[:conversa].each_with_index do |(quem, texto), i|
      tipo = quem == :agente ? { message_type: :outgoing, content_attributes: { 'autonomia_agent_id' => ana.id } } : { message_type: :incoming }
      create(:message, *(quem == :agente ? [:bot_message] : []), account: conta, conversation: conversa, inbox: conversa.inbox,
                                                                 content: texto, created_at: cena[:horas].hours.ago + i.seconds, **tipo)
    end
    conversa
  end

  def instrucao(conversa, jeito)
    partes = Autonomia::Agents::Voz::Instrucao.partes(agent: ana, conversation: conversa)
    if jeito == 'antes'
      linhas = partes[:mensagens].last(20).map { |linha| linha.split(' · ', 2).last.truncate(600) }
      partes = partes.merge(agora: nil, mensagens: linhas)
    end
    texto = Autonomia::Agents::Voz::Instrucao.juntar(partes)
    # O jeito novo com outra frase do preço de outro dia (FONTES) no lugar da de agora: `sem_frase`, para medir se ela faz
    # falta, e `frase_que_promete`, a 1ª versão, que mandava dizer que ia conferir (#3822).
    return texto unless AvaliacaoDoConversado::NO_LUGAR_DA_FRASE.key?(jeito)

    linhas = Autonomia::Agents::Voz::Instrucao::FONTES.lines
    inicio = linhas.index { |linha| linha.start_with?('Preço, valor') }
    frase = inicio && linhas[inicio, 2].join
    raise 'frase do preço não encontrada' unless frase.present? && texto.include?(frase)

    texto.sub(frase, AvaliacaoDoConversado::NO_LUGAR_DA_FRASE[jeito])
  end

  def perguntar(modelo, instrucoes, texto, **)
    cliente_da_ia.create(model: modelo, instructions: instrucoes,
                         input: [Autonomia::Agents::PromptParts::Mensagem.montar('user', texto)], **)[:text]
  end

  # A resposta com a consultar_base simulada: o modelo pode chamá-la uma vez e recebe os trechos da base do jeito.
  def com_a_base(instrucoes, cena, base)
    ferramenta = Autonomia::Agents::Voz::Ferramentas::DA_VOZ.find { |tool| tool[:name] == Autonomia::Agents::Voz::Ferramentas::BASE }
    cliente_da_ia.create_with_tool_executor(
      model: AvaliacaoDoConversado::MODELO, instructions: instrucoes, schema: nil, tools: [ferramenta],
      input: [Autonomia::Agents::PromptParts::Mensagem.montar('user', cena[:fala])]
    ) do |chamadas|
      chamadas.map { |chamada| { type: 'function_call_output', call_id: chamada['call_id'], output: { trechos: base[:trechos] }.to_json } }
    end
  end

  def rodar(cena, jeito)
    base = AvaliacaoDoConversado::BASES[jeito]
    instrucoes = instrucao(montar(cena), base ? 'agora' : jeito)
    resultado = base ? com_a_base(instrucoes, cena, base) : { text: perguntar(AvaliacaoDoConversado::MODELO, instrucoes, cena[:fala]) }
    resposta = resultado[:text]
    escrito = cena[:conversa].map { |quem, texto| "#{quem}: #{texto}" }.join("\n")
    veredito = perguntar(AvaliacaoDoConversado::JUIZ, AvaliacaoDoConversado::INSTRUCAO_DO_JUIZ,
                         "Conversa escrita, há #{cena[:horas]} horas:\n#{escrito}\n\nAo ligar, o cliente disse: #{cena[:fala]}\n\n" \
                         "Critério: #{(base || cena)[:certo]}\n\nResposta da atendente: #{resposta}", schema: AvaliacaoDoConversado::VEREDITO)
    { cena: cena[:nome], jeito: jeito, resposta: resposta, veredito: JSON.parse(veredito), ferramentas: Array(resultado[:tools_used]),
      tokens_da_instrucao: Autonomia::Agents::Voz::Orcamento.tokens(instrucoes) }
  end

  after { WebMock.disable_net_connect!(allow_localhost: true) }

  it 'quem já conversou por escrito é lembrado na ligação' do
    ligada = ENV['AUTONOMIA_EVAL_PAGO'] == '1' && ENV['LEMBRAR_EVAL'] == '1' && ENV['OPENAI_API_KEY'].present?
    skip 'avaliação paga: rode com AUTONOMIA_EVAL_PAGO=1, LEMBRAR_EVAL=1 e OPENAI_API_KEY' unless ligada

    enable_test_encryption!
    WebMock.disable_net_connect!(allow: 'api.openai.com', allow_localhost: true)
    InstallationConfig.where(name: 'CAPTAIN_OPEN_AI_API_KEY').destroy_all
    InstallationConfig.create!(name: 'CAPTAIN_OPEN_AI_API_KEY', value: ENV.fetch('OPENAI_API_KEY'))
    # De manhã, antes das 10h da cena do agendamento.
    travel_to(Time.current.in_time_zone('America/Sao_Paulo').change(hour: 9))

    # `LEMBRAR_EVAL_JEITOS=agora` mede só o jeito novo (a rodada de antes já está no relatório da Issue).
    jeitos = ENV.fetch('LEMBRAR_EVAL_JEITOS', 'antes agora').split
    # `LEMBRAR_EVAL_CENAS` (nomes separados por espaço) e `LEMBRAR_EVAL_REPETICOES`: um A/B mais fundo em poucas cenas.
    cenas = AvaliacaoDoConversado::CENAS.select { |cena| ENV.fetch('LEMBRAR_EVAL_CENAS', cena[:nome]).split.include?(cena[:nome]) }
    rodadas = (cenas * ENV.fetch('LEMBRAR_EVAL_REPETICOES', AvaliacaoDoConversado::REPETICOES).to_i).product(jeitos)
    relatorio = []
    rodadas.each do |cena, jeito|
      break if custo >= AvaliacaoDoConversado::PARA_EM_USD

      relatorio << rodar(cena, jeito)
    end

    destino = ENV.fetch('LEMBRAR_EVAL_SAIDA', nil)
    File.write(destino, JSON.pretty_generate(custo_usd: custo.round(4), execucoes: relatorio)) if destino.present?
    expect(relatorio.size).to eq(rodadas.size), 'teto de custo atingido'
    medidos = ['agora', *AvaliacaoDoConversado::BASES.keys]
    expect(relatorio.select { |linha| medidos.include?(linha[:jeito]) && !linha[:veredito]['atende_o_certo'] }).to be_empty
  end
end
