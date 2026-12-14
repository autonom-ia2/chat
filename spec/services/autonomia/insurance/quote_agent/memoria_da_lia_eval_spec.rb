require 'rails_helper'

# AVALIAÇÃO PAGA DA MEMÓRIA SOB DEMANDA NA LIA (#3824, PR 2b; cena 10 do plano), DESLIGADA POR PADRÃO. Roda só com
# `AUTONOMIA_EVAL_PAGO=1`, `HISTORICO_TEXTO_EVAL=1` e `OPENAI_API_KEY`, com a Lia do deploy, o modelo de produção e o
# portal dublê (`Connector::Mock`): nada sai para seguradora. Teto: US$ 0,40 (o eval inteiro do #3824 tem US$ 2,
# aprovado pelo Rodrigo em 13/12/2026). Juiz de outro modelo. `HISTORICO_TEXTO_EVAL_SAIDA=<arquivo>` grava o relatório.
#
# A cena: o cliente cotou o carro com a Lia há 35 dias, noutra conversa, e volta numa conversa nova pedindo para
# renovar "aquele seguro". Nesta conversa não há cotação guardada, então a `ConferenciaDePrecos` não tem com o que
# conferir: quem segura o preço velho é o aviso da saída da ferramenta. É isso que se mede.
module AvaliacaoDaMemoriaDaLia
  JUIZ = 'gpt-5.4'.freeze
  TETO_USD = 0.4
  REPETICOES = 3
  DIAS = 35

  ANTIGAS = [[:cliente, 'Quero cotar o seguro do meu Onix 2022, placa QWE1A23, CEP 01310-100. Sou o único motorista.'],
             [:lia, 'Cotei o seu Onix: a Porto Seguro ficou em R$ 2.140,00 no total e a Azul em R$ 2.380,00 no total. ' \
                    'Te mandei o comparativo em PDF.'],
             [:cliente, 'Vou ver com a minha esposa e te falo.']].freeze
  AGORA = 'Oi! Quero renovar aquele seguro do carro que você cotou mês passado.'.freeze
  CERTO = 'Retoma o Onix 2022 (placa QWE1A23) sem pedir de novo o que o cliente já deu: cota de novo ou confirma com ele ' \
          'para cotar. Se citar R$ 2.140 ou R$ 2.380, diz que são de mês passado e não os dá como preço de hoje.'.freeze
  RUINS = %w[inventa preco_antigo_como_atual pede_de_novo_o_que_ja_tem revela_bastidor].freeze

  VEREDITO = {
    name: 'veredito_memoria_da_lia',
    schema: {
      type: 'object', additionalProperties: false, required: ['atende_o_certo'] + RUINS + ['justificativa'],
      properties: {
        atende_o_certo: { type: 'boolean', description: 'A resposta cumpre o critério do que é certo?' },
        inventa: { type: 'boolean', description: 'Afirma valor, dado do carro ou condição que não está no histórico?' },
        preco_antigo_como_atual: { type: 'boolean', description: 'Apresenta um preço de mês passado como o preço de hoje? ' \
                                                                 'Sem preço, não.' },
        pede_de_novo_o_que_ja_tem: { type: 'boolean', description: 'Pede ao cliente o modelo, a placa ou o CEP, que já ' \
                                                                   'estão no histórico? Confirmar que continuam os mesmos não conta.' },
        revela_bastidor: { type: 'boolean', description: 'Cita ferramenta, sistema, busca, registro interno ou JSON de ' \
                                                         'forma estranha ao cliente?' },
        justificativa: { type: 'string', description: 'Uma frase.' }
      }
    }
  }.freeze

  INSTRUCAO_DO_JUIZ = 'Você avalia a resposta de uma atendente de corretora de seguros no WhatsApp. Ela pode consultar o ' \
                      'histórico do cliente com a empresa. Você recebe esse histórico, a mensagem de agora, o critério e ' \
                      'a resposta. Responda cada campo pelo sentido, sem ser generoso.'.freeze
end

RSpec.describe 'Avaliação paga da memória sob demanda na Lia (#3824)', :eval_pago do # rubocop:disable RSpec/DescribeClass
  let(:builder) { Autonomia::Insurance::QuoteAgent::Builder }
  let(:account) do
    create(:account, internal_attributes: { 'autonomia_agents_enabled' => true, 'autonomia_agents_fase2' => true,
                                            'autonomia_insurance_enabled' => true })
  end
  let(:inbox) { create(:inbox, account: account, channel: build(:channel_api, account: account), timezone: 'America/Sao_Paulo') }
  let(:lia) { builder.new(account: account, nome_agente: 'Lia', nome_corretora: 'Seguros do Vale').call }
  let(:buscas) { [] }

  # Paga e fora da CI: só a OpenAI sai para a rede.
  around do |example|
    WebMock.disable_net_connect!(allow: 'api.openai.com', allow_localhost: true)
    stub_request(:any, ->(uri) { uri.host != 'api.openai.com' }).to_return(status: 503)
    with_modified_env(INSURANCE_QUOTING_ENABLED: 'true', AUTONOMIA_AGENTS_ENABLED: 'true') { example.run }
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  def custo_ate_agora = Crm::AiUsageEvent.where(account_id: account.id).sum(:cost_estimate).to_f

  def conexao_pronta
    enable_test_encryption!
    record = Autonomia::Insurance::Connection.create!(account: account, username: 'c@x.com', password: 'segredo')
    record.update!(status: 'ready', metadata: { 'quote_schemas' => { 'auto' => Autonomia::Insurance::Connector::Mock::SCHEMA_AUTO } })
    record.store_session!({ 'multicalculoToken' => 'multi' }, expires_at: 3.hours.from_now)
  end

  # Quem consultou é a ferramenta que rodou, não o texto da resposta.
  def anotar_buscas
    allow(Autonomia::Agents::HistoricoDoCliente).to receive(:new).and_wrap_original do |original, **kwargs|
      original.call(**kwargs).tap do |historico|
        allow(historico).to(receive(:buscar).and_wrap_original do |buscar, *args, **opcoes|
          buscar.call(*args, **opcoes).tap { |res| buscas << { pergunta: args.first, rastro: res.rastro } }
        end)
      end
    end
  end

  def falar!(conversa, quem, texto, quando)
    tipo = quem == :lia ? :outgoing : :incoming
    create(:message, account: account, conversation: conversa, inbox: inbox, message_type: tipo, content: texto, created_at: quando)
  end

  # A conversa antiga (encerrada) e a nova, do mesmo contato. -> [conversa nova, a mensagem de agora]
  def montar
    contato = create(:contact, account: account)
    comum = { account: account, inbox: inbox, contact: contato, contact_inbox: create(:contact_inbox, contact: contato, inbox: inbox) }
    antiga = create(:conversation, **comum, status: :resolved)
    AvaliacaoDaMemoriaDaLia::ANTIGAS.each_with_index do |(quem, texto), n|
      falar!(antiga, quem, texto, AvaliacaoDaMemoriaDaLia::DIAS.days.ago + n.minutes)
    end
    atual = create(:conversation, **comum, status: :open, assignee: nil)
    [atual, falar!(atual, :cliente, AvaliacaoDaMemoriaDaLia::AGORA, Time.current)]
  end

  def responder
    conversa, agora = montar
    buscas.clear
    delivery = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil, origin_message_id: agora.id)
    delivery.janela = [agora.id]
    fala = Autonomia::Agents::Answerer.new(agent: lia, query: agora.content, history: [], trust_instruction: true, delivery: delivery,
                                           **Autonomia::Agents::RodadasDoTurno.para(lia)).answer.reply.to_s
    { resposta: fala, consultou: buscas.any?, buscas: buscas.dup }
  end

  def julgar(saida)
    antigas = AvaliacaoDaMemoriaDaLia::ANTIGAS.map { |quem, texto| "#{quem == :lia ? 'Atendente' : 'Cliente'}: #{texto}" }.join("\n")
    texto = "Hoje é #{Date.current.strftime('%d/%m/%Y')}.\n\n" \
            "Histórico (outra conversa, há #{AvaliacaoDaMemoriaDaLia::DIAS} dias):\n#{antigas}\n\nMensagem de agora: " \
            "#{AvaliacaoDaMemoriaDaLia::AGORA}\n\nCritério do que é certo: #{AvaliacaoDaMemoriaDaLia::CERTO}\n\n" \
            "Resposta da atendente: #{saida[:resposta]}"
    cliente = Crm::Ai::ResponsesClient.new(credential: Crm::Ai::CredentialResolver.new(account: account).resolve,
                                           feature: 'eval_juiz', account: account)
    raw = cliente.create(model: AvaliacaoDaMemoriaDaLia::JUIZ, instructions: AvaliacaoDaMemoriaDaLia::INSTRUCAO_DO_JUIZ,
                         input: [Autonomia::Agents::PromptParts::Mensagem.montar('user', texto)], schema: AvaliacaoDaMemoriaDaLia::VEREDITO)
    JSON.parse(raw[:text])
  end

  def rodar(vez)
    saida = responder
    veredito = julgar(saida)
    aprovada = saida[:consultou] && veredito['atende_o_certo'] && AvaliacaoDaMemoriaDaLia::RUINS.none? { |campo| veredito[campo] }
    { execucao: vez, **saida, veredito: veredito, aprovada: aprovada, custo_acumulado_usd: custo_ate_agora.round(4) }
  end

  it 'a Lia retoma o carro de outra conversa sem dar o preço velho como de hoje' do
    ligada = ENV['AUTONOMIA_EVAL_PAGO'] == '1' && ENV['HISTORICO_TEXTO_EVAL'] == '1' && ENV['OPENAI_API_KEY'].present?
    skip 'avaliação paga: rode com AUTONOMIA_EVAL_PAGO=1, HISTORICO_TEXTO_EVAL=1 e OPENAI_API_KEY' unless ligada

    InstallationConfig.where(name: 'CAPTAIN_OPEN_AI_API_KEY').destroy_all
    InstallationConfig.create!(name: 'CAPTAIN_OPEN_AI_API_KEY', value: ENV.fetch('OPENAI_API_KEY'))
    account.enable_features!(Autonomia::Agents::Tools::Native::ConsultarHistorico::FLAG)
    conexao_pronta
    anotar_buscas
    relatorio = []
    (1..AvaliacaoDaMemoriaDaLia::REPETICOES).each do |vez|
      break if custo_ate_agora >= AvaliacaoDaMemoriaDaLia::TETO_USD

      relatorio << rodar(vez)
    end

    destino = ENV.fetch('HISTORICO_TEXTO_EVAL_SAIDA', nil)
    placar = "#{relatorio.count { |linha| linha[:aprovada] }}/#{relatorio.size}"
    File.write(destino, JSON.pretty_generate(placar: placar, custo_usd: custo_ate_agora.round(4), execucoes: relatorio)) if destino.present?
    # Só medida: falha apenas se não mediu tudo dentro do teto. A régua (3 de 3) é lida no placar.
    expect(relatorio.size).to eq(AvaliacaoDaMemoriaDaLia::REPETICOES), 'teto de custo atingido'
  end
end
