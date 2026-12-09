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

  after { ::Redis::Alfred.delete("waha:ligacao:aviso_da_chave:sem_credito:#{account.id}") }

  def falha(**opcoes)
    allow(resumo).to receive(:perform).and_raise(Crm::Ai::ResponsesClient::Error.new('falhou', **opcoes))
  end

  def estado
    Waha::Ligacoes::Resumo.estado(call.reload)
  end

  it 'sem a chave da conta: a conversa mostra o caminho para ativar, sem aviso no sino' do
    allow(resumo).to receive(:perform).and_raise(Waha::Ligacoes::Resumo::Parou, 'sem_chave')

    expect { described_class.perform_now(call.id) }.not_to change(Notification, :count)
    expect(estado).to eq('sem_chave')
  end

  it 'falha passageira tenta de novo mais tarde; esgotadas as tentativas, "não deu"' do
    falha(status: 503)

    expect { described_class.perform_now(call.id) }.to have_enqueued_job(described_class).with(call.id, 1)

    described_class.perform_now(call.id, described_class::ESPERAS.size)
    expect(estado).to eq('nao_deu')
  end

  it 'sem crédito: para, avisa os administradores uma vez e tenta de hora em hora' do
    falha(status: 429, code: 'insufficient_quota')

    expect { described_class.perform_now(call.id) }.to have_enqueued_job(described_class).with(call.id, 1)
    expect(estado).to eq('sem_credito')
    aviso = Notification.find_by!(user: admin, notification_type: :ia_da_conta)
    expect(aviso).to have_attributes(primary_actor: account.hooks.find_by(app_id: 'crm_kanban_ai'), meta: { 'estado' => 'sem_credito' })

    expect { described_class.perform_now(call.id, 1) }.not_to change(Notification, :count)
    expect { described_class.perform_now(call.id, described_class::SEM_CREDITO_TENTATIVAS) }.not_to have_enqueued_job(described_class)
  end

  it 'chave recusada: para e avisa, sem tentar de novo' do
    falha(status: 401)

    expect { described_class.perform_now(call.id) }.not_to have_enqueued_job(described_class)
    expect(estado).to eq('chave_invalida')
    expect(Notification.where(user: admin, notification_type: :ia_da_conta).count).to eq(1)
  ensure
    ::Redis::Alfred.delete("waha:ligacao:aviso_da_chave:chave_invalida:#{account.id}")
  end
end
