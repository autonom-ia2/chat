require 'rails_helper'

RSpec.describe Notification::RemoveDuplicateNotificationJob do
  let(:user) { create(:user) }
  let(:conversation) { create(:conversation) }

  it 'enqueues the job' do
    duplicate_notification = create(:notification, user: user, notification_type: 'conversation_creation', primary_actor: conversation)
    expect do
      described_class.perform_later(duplicate_notification)
    end.to have_enqueued_job(described_class)
      .on_queue('default')
  end

  it 'removes duplicate notifications' do
    create(:notification, user: user, notification_type: 'conversation_creation', primary_actor: conversation)
    duplicate_notification = create(:notification, user: user, notification_type: 'conversation_creation', primary_actor: conversation)

    described_class.perform_now(duplicate_notification)
    expect(Notification.count).to eq(1)
  end

  # #4143: o aviso do dia e o pedido de autorização têm o mesmo ator, e o pedido ainda espera alguém.
  it 'keeps a pending request when a plain notification about the same actor arrives' do
    pedido = create(:notification, user: user, primary_actor: conversation, meta: { 'pedido' => 'autorizar_lembrete' })
    do_dia = create(:notification, user: user, primary_actor: conversation)

    described_class.perform_now(do_dia)
    expect(Notification.all).to contain_exactly(pedido, do_dia)
  end
end
