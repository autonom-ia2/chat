require 'rails_helper'

describe Waha::Ligacoes::AvisoDaChave do
  let(:account) { create(:account) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let!(:agente) { create(:user, account: account, role: :agent) }

  after { Redis::Alfred.delete("waha:ligacao:aviso_da_chave:sem_credito:#{account.id}") }

  it 'sem a chave da conta, não há o que avisar' do
    expect { described_class.new(account, 'sem_credito').avisar }.not_to change(Notification, :count)
  end

  context 'with the account OpenAI key' do
    let!(:hook) do
      allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
      create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'sk-da-conta' })
    end

    it 'avisa só quem administra, uma vez por janela, só no painel' do
      expect { described_class.new(account, 'sem_credito').avisar }
        .to change(Notification, :count).by(1)
        .and not_have_enqueued_job(Notification::PushNotificationJob)
        .and not_have_enqueued_job(Notification::EmailNotificationJob)

      aviso = Notification.last
      expect(aviso).to have_attributes(user: admin, notification_type: 'ia_da_conta', primary_actor: hook)
      expect(aviso.push_message_body).to include('OpenAI')
      expect(aviso.push_event_data[:primary_actor]).to eq(id: hook.id, app_id: 'crm_kanban_ai')
      expect(Notification.where(user: agente)).to be_empty

      expect { described_class.new(account, 'sem_credito').avisar }.not_to change(Notification, :count)
    end
  end
end
