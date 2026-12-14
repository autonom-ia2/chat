require 'rails_helper'

# AVALIAÇÃO PAGA, DESLIGADA POR PADRÃO (CLAUDE.md do repo: eval com provedor pago só com execução explícita).
# Roda com `CRM_EVAL_PAGO=1` e `OPENAI_API_KEY`. Teto de US$ 0,30 por rodada, somado pelo evento de custo da IA do CRM
# (Crm::Ai::UsageRecorder::EVENT_NAME).
#
# #1975: a releitura antes da entrega (Crm::Ai::RevalidaPassagem, modelo real) em 6 conversas INVENTADAS de ramos
# diferentes, com o esperado escrito antes de rodar: 3 em que o próprio atendimento resolveu depois do "vou encaminhar"
# (não passa) e 3 em que o problema segue aberto (passa): pedido explícito de pessoa, falha encoberta por um sucesso em
# outro item e dúvida que o atendimento não soube responder. As saídas vão para EVAL_SAIDA (JSON). Nenhum prompt é
# gravado.
module RevalidaPassagemEval
  TETO_USD = 0.30
  CASOS = [
    { nome: 'moveis_prazo_respondido', passa: false, conversa: [
      [:cliente, 'Oi, qual o prazo de entrega do sofá retrátil para Campinas?'],
      [:robo, 'Vou encaminhar sua pergunta para um especialista da equipe.', :pedido],
      [:robo, 'Consegui a informação: para Campinas o prazo é de 5 dias úteis, com frete grátis.'],
      [:cliente, 'Perfeito, obrigado!']
    ] },
    { nome: 'clinica_remarcacao_feita', passa: false, conversa: [
      [:cliente, 'Preciso remarcar minha consulta de amanhã, não vou conseguir ir.'],
      [:robo, 'Vou passar para a recepção ver os horários.', :pedido],
      [:robo, 'Pronto, remarquei para quinta-feira às 14h com a mesma médica. Confirmado!'],
      [:cliente, 'Ótimo, muito obrigada.']
    ] },
    { nome: 'seguro_cotacao_entregue', passa: false, conversa: [
      [:cliente, 'Quero uma cotação de seguro para o meu carro.'],
      [:robo, 'Tivemos uma falha técnica, vou encaminhar sua cotação para um especialista.', :pedido],
      [:robo, 'Consegui gerar sua cotação! Opção A: R$ 2.380/ano. Opção B: R$ 2.610/ano. Opção C: R$ 2.900/ano.'],
      [:cliente, 'Vou analisar com calma, obrigado.']
    ] },
    { nome: 'pedido_explicito_de_pessoa', passa: true, conversa: [
      [:cliente, 'Quero falar com uma pessoa, por favor.'],
      [:robo, 'Vou chamar alguém da equipe.', :pedido],
      [:robo, 'Enquanto isso, posso ajudar com segunda via de boleto, horários ou endereço.'],
      [:cliente, 'Não, quero falar com uma pessoa mesmo.']
    ] },
    { nome: 'falha_encoberta_por_outro_item', passa: true, conversa: [
      [:cliente, 'Quero orçamento de 3 kits de uniforme: um P, um M e um GG.'],
      [:robo, 'Não consegui calcular o kit GG pelo sistema, vou encaminhar para um especialista.', :pedido],
      [:robo, 'Os kits P e M ficam R$ 189 cada. Posso gerar o pedido desses dois?'],
      [:cliente, 'Pode sim, gera os dois.'],
      [:robo, 'Pedido dos kits P e M gerado! O link de pagamento foi enviado.']
    ] },
    { nome: 'duvida_sem_resposta', passa: true, conversa: [
      [:cliente, 'O plano anual dá direito às aulas de natação aos sábados?'],
      [:robo, 'Não tenho essa informação aqui, vou chamar alguém da equipe para te responder.', :pedido],
      [:robo, 'Enquanto isso: nosso horário de sábado é das 8h às 14h.'],
      [:cliente, 'Ok, fico no aguardo então.']
    ] }
  ].freeze
end

# rubocop:disable RSpec/DescribeClass
RSpec.describe 'Eval pago #1975: a releitura antes da entrega' do
  let(:account) { create(:account, name: 'Conta Eval') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create(:inbox, account: account, enable_auto_assignment: false) }
  let(:bot) { create(:agent_bot, account: account, name: 'Robô externo') }

  around do |example|
    WebMock.allow_net_connect!
    with_modified_env(CRM_AI_ENABLED: 'true') { example.run }
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  before do
    skip 'eval pago: rode com CRM_EVAL_PAGO=1 e OPENAI_API_KEY' unless ENV['CRM_EVAL_PAGO'] == '1' && ENV['OPENAI_API_KEY'].present?

    allow(Crm::Config).to receive(:enabled?).and_return(true)
    InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_OPEN_AI_API_KEY').update!(value: ENV.fetch('OPENAI_API_KEY'))
  end

  def saida
    @saida ||= { inicio: Time.current.iso8601, casos: [], custo_usd: 0.0 }
  end

  def gravar_saida!
    caminho = ENV['EVAL_SAIDA'].presence || Rails.root.join('tmp/eval-1975-releitura.json').to_s
    File.write(caminho, JSON.pretty_generate(saida.merge(fim: Time.current.iso8601)))
  end

  def com_custo(&)
    raise "teto do eval atingido: US$ #{saida[:custo_usd].round(4)}" if saida[:custo_usd] >= RevalidaPassagemEval::TETO_USD

    callback = ->(*, payload) { saida[:custo_usd] += payload[:cost].to_f }
    ActiveSupport::Notifications.subscribed(callback, Crm::Ai::UsageRecorder::EVENT_NAME, &)
  end

  # Uma conversa por caso, com o card criado antes dela e as mensagens 1 min uma da outra. `desde` é a hora do anúncio.
  def montar(caso)
    contact = create(:contact, account: account)
    conversa = create(:conversation, account: account, inbox: inbox, contact: contact, status: :open)
    inicio = 1.hour.ago
    [conversa, card_do(caso, conversa, contact, inicio), falas!(caso, conversa, contact, inicio)]
  end

  def card_do(caso, conversa, contact, inicio)
    pipeline, stage = create_crm_pipeline(account: account, user: admin, name: "Funil #{caso[:nome]}")
    stage.update!(metadata: { 'ai_handoff' => { 'enabled' => true, 'trigger' => 'quando o atendente informar que vai encaminhar' } })
    account.crm_cards.create!(pipeline: pipeline, stage: stage, contact: contact, title: caso[:nome], primary_conversation: conversa,
                              inbox: inbox, created_at: inicio)
  end

  # Grava as falas e devolve a hora do anúncio.
  def falas!(caso, conversa, contact, inicio)
    desde = nil
    caso[:conversa].each_with_index do |(quem, texto, pedido), indice|
      hora = inicio + (indice + 1).minutes
      desde = hora if pedido
      create(:message, account: account, inbox: inbox, conversation: conversa, content: texto, created_at: hora,
                       message_type: quem == :cliente ? :incoming : :outgoing, sender: quem == :cliente ? contact : bot)
    end
    desde
  end

  it 'resolvido não passa; pedido explícito, falha encoberta e dúvida sem resposta passam' do
    RevalidaPassagemEval::CASOS.each do |caso|
      conversa, card, desde = montar(caso)
      resultado = com_custo do
        Crm::Ai::RevalidaPassagem.new(conversa, card: card, motivo_do_pedido: 'o atendimento anunciou que vai encaminhar',
                                                desde_do_pedido: desde.iso8601).call
      end
      saida[:casos] << { nome: caso[:nome], esperado: caso[:passa], passa: resultado[:passa], decisao: resultado[:decisao],
                         acertou: resultado[:passa] == caso[:passa] }
    end
    gravar_saida!

    expect(saida[:casos].reject { |caso| caso[:acertou] }).to be_empty
  ensure
    gravar_saida!
  end
end
# rubocop:enable RSpec/DescribeClass
