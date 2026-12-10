require 'rails_helper'

# #3637, item 2: os gatilhos "Ligação recebida", "Ligação perdida" e "Ligação encerrada com resumo". A ligação vira
# evento (Call::Eventos), o despacho chega ao AutomacaoListener e a automação começa na conversa da ligação, uma vez
# por ligação.
RSpec.describe Autonomia::Automacao::Ligacao, :automacao_motor do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:conversa) { create(:conversation, account: account, status: :open) }
  let(:execucoes) { Autonomia::Automacao::Execucao }

  before { ligar_motor(account) }

  after { Current.reset }

  def ligada(tipo) = automacao_ligada(account, admin, [esperar_passo('p1')], gatilho: { 'tipo' => tipo })

  def ligacao(**atributos) = create(:call, conversation: conversa, provider: :waha, **atributos)

  # O despacho de verdade: o EventDispatcherJob leva o evento aos listeners. A Partida só enfileira a rodada.
  def com_despacho(&) = perform_enqueued_jobs(only: EventDispatcherJob, &)

  it 'a ligação do cliente que ninguém atende começa a automação de "Ligação perdida" na conversa', :aggregate_failures do
    definicao = ligada(described_class::PERDIDA)
    call = com_despacho { ligacao }

    com_despacho { call.update!(status: 'no_answer') }

    expect(execucoes.sole).to have_attributes(automacao_id: definicao.id, alvo: conversa, chave_gatilho: 'ligacao.perdida',
                                              evento: "ligacao.perdida:#{call.id}")
  end

  it 'a ligação atendida não começa a de "Ligação perdida"' do
    ligada(described_class::PERDIDA)
    call = com_despacho { ligacao }

    com_despacho do
      call.update!(status: 'in_progress', started_at: 1.minute.ago, accepted_by_agent: admin)
      call.update!(status: 'completed', duration_seconds: 60)
    end

    expect(execucoes.count).to eq(0)
  end

  it 'a ligação que chega começa a de "Ligação recebida", e a perdida não começa a de outro tipo', :aggregate_failures do
    recebida = ligada(described_class::RECEBIDA)
    call = com_despacho { ligacao }
    com_despacho { call.update!(status: 'no_answer') }

    expect(execucoes.sole).to have_attributes(automacao_id: recebida.id, evento: "ligacao.recebida:#{call.id}")
  end

  it 'o resumo pronto começa a de "Ligação encerrada com resumo", uma vez só, também com o resumo refeito' do
    ligada(described_class::COM_RESUMO)
    call = com_despacho { ligacao(direction: :outgoing, status: 'completed', started_at: 2.minutes.ago, duration_seconds: 90) }
    resumo = Waha::Ligacoes::Resumo.new(call)

    com_despacho do
      resumo.marcar!(estado: 'pronto', quis: 'Cotação do seguro')
      resumo.marcar!(estado: 'pronto', quis: 'Cotação do seguro auto')
    end

    expect(execucoes.sole.evento).to eq("ligacao.encerrada_com_resumo:#{call.id}")
  end

  it 'o mesmo evento entregue de novo não abre outra execução' do
    ligada(described_class::PERDIDA)
    call = com_despacho { ligacao }
    com_despacho { call.update!(status: 'no_answer') }
    execucoes.update_all(estado: 'concluida', travada_em: nil, due_at: nil, finalizada_em: Time.current) # rubocop:disable Rails/SkipsModelValidations

    Autonomia::AutomacaoListener.instance.ligacao_perdida(Events::Base.new(described_class::PERDIDA, Time.zone.now, call: call))

    expect(execucoes.count).to eq(1)
  end

  it 'a conversa sem ligação não começa nenhuma das três' do
    described_class::TIPOS.each { |tipo| ligada(tipo) }

    com_despacho do
      create(:message, conversation: conversa, account: account, inbox: conversa.inbox, message_type: :incoming)
      conversa.update!(status: :resolved)
    end

    expect(execucoes.count).to eq(0)
  end

  it 'os gatilhos são da conversa, num grupo próprio no editor, oferecidos só com as ligações pelo painel', :aggregate_failures do
    catalogo = Autonomia::Automacao::Catalogo.todos['gatilhos'].select { |item| described_class.da_ligacao?(item['tipo']) }

    expect(catalogo.pluck('tipo')).to eq(described_class::TIPOS)
    expect(catalogo.pluck('alvo', 'grupo', 'requer').uniq).to eq([%w[Conversation ligacao ligacoes_no_painel]])
    expect(described_class::TIPOS.map { |tipo| Autonomia::Automacao::Gatilhos.disponivel?(tipo, account) }).to all(be(true))
  end

  it 'o editor sabe se o resumo das ligações está ativo na conta (sem a chave, o gatilho do resumo nunca dispara)' do
    expect(described_class.resumo_na_conta(account)).to eq('sem_chave')

    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-de-teste' })

    expect(described_class.resumo_na_conta(account.reload)).to eq('ativo')
  end

  it 'no ensaio, a conversa sem a ligação do gatilho não entraria, e a com ela entraria', :aggregate_failures do
    motivo = lambda do |tipo|
      Autonomia::Automacao::ConversasDoEnsaio.new(gatilho: { 'tipo' => tipo }, conta: account, usuario: admin).motivo(conversa, nil, nil)
    end

    expect(described_class::TIPOS.map(&motivo)).to eq(%w[sem_ligacao_recebida sem_ligacao_perdida sem_ligacao_com_resumo])

    ligacao(status: 'no_answer')

    expect(described_class::TIPOS.map(&motivo)).to eq([nil, nil, 'sem_ligacao_com_resumo'])
  end
end
