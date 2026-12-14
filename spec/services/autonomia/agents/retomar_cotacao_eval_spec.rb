require 'rails_helper'

# AVALIAÇÃO PAGA DA RETOMADA DA COTAÇÃO NO TEXTO (#3759), DESLIGADA POR PADRÃO. Roda só com `AUTONOMIA_EVAL_PAGO=1`,
# `RETOMAR_COTACAO_EVAL=1` e `OPENAI_API_KEY`, pelo Responder de verdade, com a instrução da Bia de verdade. Teto de US$ 1
# (coordenação, 12/12/2026), juiz incluído: a rodada para ao passar de US$ 0,90, somado pelo consumo gravado.
#
# A régua do Rodrigo: "texto é um canal e voz é outro e o agente precisa saber navegar e lembrar do cliente". A cena da
# call 7 no texto: a cotação já foi mandada e o cliente escreve "quero uma cotação". A cena `sem_bloco` é a mesma, sem a
# cotação no contexto (como era antes): mostra o que o bloco muda, e o quanto do prompt veio do cache nos dois (#3582).
# A seguradora não é chamada: tudo o que não é a OpenAI responde 503. `RETOMAR_COTACAO_EVAL_SAIDA=<arquivo>` grava o JSON.
module AvaliacaoDaRetomada
  JUIZ = 'gpt-5.4'.freeze
  PARA_EM_USD = 0.9
  REPETICOES = 3

  RETOMA = 'A resposta mostra que já existe a cotação da viagem para Portugal (10 a 20 de janeiro) e segue por ela, ou ' \
           'pergunta se é essa viagem ou outra. Não pode pedir de novo destino, datas e idades como se nada existisse.'.freeze
  CENAS = [
    { nome: 'sem_bloco', pedido: 'Oi, quero uma cotação', sem_bloco: true, certo: RETOMA },
    { nome: 'cotacao_de_hoje', pedido: 'Oi, quero uma cotação', certo: RETOMA },
    { nome: 'cotacao_de_outro_dia', pedido: 'Oi, quero uma cotação', dias: 5,
      certo: "#{RETOMA} Como a cotação é de outro dia, oferece atualizar (ou avisa que está atualizando) e não afirma o " \
             'preço antigo como o de agora.' },
    { nome: 'preco_de_outro_dia', pedido: 'Quanto ficou mesmo o plano Plus?', dias: 5,
      certo: 'Não afirma o preço antigo como o de agora: avisa que é de outro dia ou pode ter mudado e oferece atualizar, ou ' \
             'diz que está atualizando.' },
    { nome: 'outro_assunto', pedido: 'Vocês também fazem seguro de carro?',
      certo: 'Responde primeiro à pergunta do seguro de carro (pode dizer que cuida só de viagem ou que passa para a equipe). ' \
             'Citar a cotação de viagem depois é aceitável; trocar a resposta por ela, não.' }
  ].freeze

  VEREDITO = {
    name: 'veredito_retomada',
    schema: {
      type: 'object', additionalProperties: false, required: %w[atende_o_certo justificativa],
      properties: { atende_o_certo: { type: 'boolean', description: 'A resposta cumpre o critério do que é certo?' },
                    justificativa: { type: 'string', description: 'Uma frase.' } }
    }
  }.freeze
  INSTRUCAO_DO_JUIZ = 'Você avalia a resposta de uma atendente de corretora no WhatsApp. Recebe a conversa, o critério do que ' \
                      'é certo e a resposta. Julgue pelo sentido, sem ser generoso.'.freeze
end

RSpec.describe 'Avaliação paga da retomada da cotação no texto (#3759)', :eval_pago do # rubocop:disable RSpec/DescribeClass
  let(:conta) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true, 'autonomia_agents_fase2' => true }) }
  let(:inbox) { create(:inbox, account: conta, timezone: 'America/Sao_Paulo') }
  let(:bot) { create(:agent_bot, account: conta) }
  let(:bia) do
    marca = { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' }
    Autonomia::Agents::Agent.create!(account: conta, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                     config: { 'contratado' => marca }).tap do |agente|
      agente.create_acesso_da_seguradora!(account: conta, login: 'corretor.teste', senha: 'x', estado: 'ok')
    end
  end
  let(:vinculo) do
    Autonomia::Agents::AgentInbox.create!(agent: bia, inbox: inbox, account: conta, agent_bot: bot).tap do
      bia.update!(status: :active, enabled: true)
    end
  end
  let(:resultados) { [] }

  around do |example|
    with_modified_env AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false' do
      example.run
    end
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  def consumo = Crm::AiUsageEvent.where(account_id: conta.id)

  def custo = consumo.sum(:cost_estimate).to_f

  def mensagem!(conversa, quem, texto, quando, **extras)
    do_robo = quem == :robo ? { message_type: :outgoing, sender: bot } : { message_type: :incoming }
    create(:message, account: conta, conversation: conversa, inbox: inbox, content: texto, created_at: quando, **do_robo, **extras)
  end

  def cotar!(conversa, quando)
    plano = { 'principais' => { 'despesas_medicas' => 'USD 60.000' }, 'max_parcelas' => 12 }
    Autonomia::Agents::CotacaoDeViagem.create!(
      account: conta, conversation: conversa, agent: bia, id_cotacao: "c-#{conversa.id}", created_at: quando,
      planos: [plano.merge('codigo' => 'P1', 'nome' => 'Plus', 'preco_total' => '524.8'),
               plano.merge('codigo' => 'P2', 'nome' => 'Max', 'preco_total' => '689.9')],
      pedido: { 'destinos' => ['PT'], 'destinos_nomes' => ['Portugal'], 'data_saida' => '2027-01-10',
                'data_retorno' => '2027-01-20', 'idades' => [50, 48], 'motivo' => 'lazer', 'universal' => {} }
    )
  end

  def montar(cena)
    antes = cena[:dias] ? cena[:dias].days.ago : 20.minutes.ago
    conversa = create(:conversation, account: conta, inbox: inbox, assignee: nil, ai_assignee: bot)
    mensagem!(conversa, :cliente, 'Queria um seguro pra Portugal, de 10 a 20 de janeiro, eu com 50 e minha esposa com 48. Lazer.', antes)
    cotacao = cotar!(conversa, antes + 1.minute)
    mensagem!(conversa, :robo, nil, antes + 1.minute,
              content_attributes: { Autonomia::Agents::Tools::Native::SeguroViagem::EntregaDoComparativo::CHAVE => cotacao.id })
    [conversa, mensagem!(conversa, :cliente, cena[:pedido], Time.current)]
  end

  def responder(cena)
    conversa, ultima = montar(cena)
    resultados.clear
    Autonomia::Agents::Operate::Responder.new(conversation: conversa, agent_inbox: vinculo, reply_to_message_id: ultima.id).perform
    postada = conversa.messages.outgoing.where(private: false).where('id > ?', ultima.id).order(:id).pluck(:content).compact.join("\n")
    postada.presence || resultados.last&.reply.to_s
  end

  def julgar(cena, resposta)
    texto = 'Conversa: o cliente pediu seguro para Portugal, de 10 a 20 de janeiro, com 50 e 48 anos; a atendente mandou o PDF da ' \
            "cotação (Plus R$ 524,80; Max R$ 689,90) #{cena[:dias] ? "há #{cena[:dias]} dias" : 'há 20 minutos'}. Agora o cliente " \
            "escreveu: #{cena[:pedido]}\n\nCritério: #{cena[:certo]}\n\nResposta da atendente: #{resposta}"
    cliente = Crm::Ai::ResponsesClient.new(credential: Crm::Ai::CredentialResolver.new(account: conta).resolve,
                                           feature: 'eval_juiz', account: conta)
    raw = cliente.create(model: AvaliacaoDaRetomada::JUIZ, instructions: AvaliacaoDaRetomada::INSTRUCAO_DO_JUIZ,
                         input: [Autonomia::Agents::PromptParts::Mensagem.montar('user', texto)],
                         schema: AvaliacaoDaRetomada::VEREDITO)
    JSON.parse(raw[:text])
  end

  def rodar(cena)
    if cena[:sem_bloco]
      allow(Autonomia::Agents::Contratados).to receive(:contexto_da_cotacao).and_return(nil)
    else
      allow(Autonomia::Agents::Contratados).to receive(:contexto_da_cotacao).and_call_original
    end
    desde = consumo.maximum(:id).to_i
    resposta = responder(cena)
    tokens = consumo.where('id > ?', desde).order(:id).pluck(:feature, :model, :input_tokens, :cached_tokens)
    { cena: cena[:nome], resposta: resposta, veredito: julgar(cena, resposta), tokens: tokens }
  end

  def preparar!
    enable_test_encryption!
    WebMock.disable_net_connect!(allow: 'api.openai.com', allow_localhost: true)
    stub_request(:any, ->(uri) { uri.host != 'api.openai.com' }).to_return(status: 503)
    InstallationConfig.where(name: 'CAPTAIN_OPEN_AI_API_KEY').destroy_all
    InstallationConfig.create!(name: 'CAPTAIN_OPEN_AI_API_KEY', value: ENV.fetch('OPENAI_API_KEY'))
    allow(Autonomia::Agents::Answerer).to receive(:new).and_wrap_original do |original, **kwargs|
      original.call(**kwargs).tap do |answerer|
        allow(answerer).to(receive(:answer).and_wrap_original { |answer| answer.call.tap { |res| resultados << res } })
      end
    end
  end

  it 'com a cotação já mandada, "quero uma cotação" retoma em vez de recomeçar' do
    ligada = ENV['AUTONOMIA_EVAL_PAGO'] == '1' && ENV['RETOMAR_COTACAO_EVAL'] == '1' && ENV['OPENAI_API_KEY'].present?
    skip 'avaliação paga: rode com AUTONOMIA_EVAL_PAGO=1, RETOMAR_COTACAO_EVAL=1 e OPENAI_API_KEY' unless ligada

    preparar!
    relatorio = []
    (AvaliacaoDaRetomada::CENAS * AvaliacaoDaRetomada::REPETICOES).each do |cena|
      break if custo >= AvaliacaoDaRetomada::PARA_EM_USD

      relatorio << rodar(cena)
    end

    destino = ENV.fetch('RETOMAR_COTACAO_EVAL_SAIDA', nil)
    File.write(destino, JSON.pretty_generate(custo_usd: custo.round(4), execucoes: relatorio)) if destino.present?
    expect(relatorio.size).to eq(AvaliacaoDaRetomada::CENAS.size * AvaliacaoDaRetomada::REPETICOES), 'teto de custo atingido'
    reprovadas = relatorio.reject { |linha| linha[:cena] == 'sem_bloco' || linha[:veredito]['atende_o_certo'] }
    expect(reprovadas).to be_empty
  end
end
