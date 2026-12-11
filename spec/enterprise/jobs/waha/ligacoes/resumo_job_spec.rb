require 'rails_helper'

RSpec.describe Waha::Ligacoes::ResumoJob do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:conversation) { create(:conversation, account: account) }
  let(:call) do
    create(:call, conversation: conversation, provider: :waha, provider_call_id: 'C1', status: 'completed',
                  meta: { 'gravacao' => { 'estado' => 'pronta' } })
  end
  let(:resumo) { Waha::Ligacoes::Resumo.new(call) }

  before do
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'sk-da-conta' })
    admin
    allow(Waha::Ligacoes::Resumo).to receive(:new).and_return(resumo)
    allow(ActionCable.server).to receive(:broadcast)
  end

  after do
    %w[sem_credito chave_invalida].each { |estado| Redis::Alfred.delete("waha:ligacao:aviso_da_chave:#{estado}:#{account.id}") }
    Redis::Alfred.delete("waha:ligacao:resumo:#{call.id}")
  end

  def falha(erro = nil, **opcoes)
    allow(resumo).to receive(:perform).and_raise(erro || Crm::Ai::ResponsesClient::Error.new('falhou', **opcoes))
  end

  def estado
    Waha::Ligacoes::Resumo.estado(call.reload)
  end

  def cadeia
    call.reload.meta.dig('resumo', 'cadeia')
  end

  it 'sem a chave da conta: a conversa mostra o caminho para ativar, sem aviso no sino' do
    falha(Waha::Ligacoes::Resumo::Parou.new('sem_chave'))

    expect { described_class.perform_now(call.id) }.not_to change(Notification, :count)
    expect(estado).to eq('sem_chave')
  end

  it 'falha passageira tenta de novo mais tarde; esgotadas as tentativas, "não deu"' do
    falha(status: 503)

    expect { described_class.perform_now(call.id) }.to have_enqueued_job(described_class).with(call.id, 1, 0, kind_of(String))
    expect(estado).to eq('fazendo')

    described_class.perform_now(call.id, described_class::ESPERAS.size)
    expect(estado).to eq('nao_deu')
  end

  it 'conta a espera do crédito e a falha passageira em separado' do
    falha(status: 503)

    expect { described_class.perform_now(call.id, 0, 3) }.to have_enqueued_job(described_class).with(call.id, 1, 3, kind_of(String))
  end

  it 'sem crédito: para, avisa os administradores uma vez e tenta de hora em hora' do
    falha(status: 429, code: 'insufficient_quota')

    expect { described_class.perform_now(call.id) }.to have_enqueued_job(described_class).with(call.id, 0, 1, kind_of(String))
    expect(cadeia).to be_present
    expect(estado).to eq('sem_credito')
    aviso = Notification.find_by!(user: admin, notification_type: :ia_da_conta)
    expect(aviso).to have_attributes(primary_actor: account.hooks.find_by(app_id: 'crm_kanban_ai'), meta: { 'estado' => 'sem_credito' })

    expect { described_class.perform_now(call.id, 0, 1) }.not_to change(Notification, :count)
    expect { described_class.perform_now(call.id, 0, described_class::SEM_CREDITO_TENTATIVAS) }.not_to have_enqueued_job(described_class)
    # Depois de um dia, não fica "sem crédito" para sempre: "Não deu", com o caminho de tentar de novo (#3606).
    expect(estado).to eq('nao_deu')
  end

  it 'chave recusada: para e avisa, sem tentar de novo' do
    falha(status: 401)

    expect { described_class.perform_now(call.id) }.not_to have_enqueued_job(described_class)
    expect(estado).to eq('chave_invalida')
    expect(Notification.where(user: admin, notification_type: :ia_da_conta).count).to eq(1)
  end

  it 'resposta da IA que não dá para ler: "não deu", sem o Sidekiq repetir' do
    falha(JSON::ParserError.new('unexpected end of input'))

    expect { described_class.perform_now(call.id) }.not_to raise_error
    expect(estado).to eq('nao_deu')
  end

  describe 'um resumo por ligação' do
    before { allow(resumo).to receive(:perform) }

    it 'o que já está pronto não se refaz' do
      call.update!(meta: call.meta.merge('resumo' => { 'estado' => 'pronto' }))

      described_class.perform_now(call.id)

      expect(resumo).not_to have_received(:perform)
    end

    it 'com outro job da mesma ligação rodando, sai sem fazer nada' do
      Redis::Alfred.set("waha:ligacao:resumo:#{call.id}", 1, ex: 60)

      described_class.perform_now(call.id)

      expect(resumo).not_to have_received(:perform)
    end

    # #3565: o estado é relido já com a trava.
    it 'o resumo que outro job terminou logo antes de este pegar a trava não se refaz' do
      allow(Redis::Alfred).to receive(:set).and_wrap_original do |original, *args, **opcoes|
        Call.find(call.id).merge_meta!('resumo' => { 'estado' => 'pronto' })
        original.call(*args, **opcoes)
      end

      described_class.perform_now(call.id)

      expect(resumo).not_to have_received(:perform)
    end

    it 'a tentativa agendada antes de um pedido novo sai sem fazer nada' do
      call.update!(meta: call.meta.merge('resumo' => { 'estado' => 'fazendo', 'cadeia' => 'nova' }))

      described_class.perform_now(call.id, 0, 1, 'antiga')
      expect(resumo).not_to have_received(:perform)

      described_class.perform_now(call.id, 0, 1, 'nova')
      expect(resumo).to have_received(:perform)
    end
  end

  # #3637: com o resumo pronto, a ligação passa pelo opt-out da primeira resposta à campanha; sem resumo, não.
  describe 'o opt-out da campanha' do
    before { allow(CampaignJourney::OptOutReply).to receive(:ligacao_resumida) }

    it 'resumo pronto: avisa o opt-out com a ligação' do
      allow(resumo).to receive(:perform) { resumo.marcar!(estado: 'pronto', quis: 'Cotar seguro auto') }

      described_class.perform_now(call.id)

      expect(CampaignJourney::OptOutReply).to have_received(:ligacao_resumida).with(call)
    end

    it 'resumo que não saiu: não avisa' do
      falha(Waha::Ligacoes::Resumo::Parou.new('sem_chave'))

      described_class.perform_now(call.id)

      expect(CampaignJourney::OptOutReply).not_to have_received(:ligacao_resumida)
    end
  end
end
