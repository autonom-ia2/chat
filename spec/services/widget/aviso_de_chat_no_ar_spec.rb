require 'rails_helper'

# #3931 — o aviso no sino "o chat está no ar": uma vez por canal, só quando o chat aparece no site do próprio canal, só para
# quem cuida dos canais, só no painel.
RSpec.describe Widget::AvisoDeChatNoAr do
  let(:account) { create(:account, locale: 'pt_BR') }
  let!(:admin) { create(:user, :administrator, account: account) }
  let!(:agente) { create(:user, account: account, role: :agent) }
  let(:web_widget) { create(:channel_widget, account: account, website_url: 'https://www.loja.com.br') }
  let(:avisos) { Notification.where(account: account, notification_type: 'site_no_ar') }

  before { account.enable_features!('conectar_site_novo') }

  # Cada visita lê o canal do banco, como o job.
  def visita(origem = 'https://loja.com.br')
    described_class.new(Channel::WebWidget.find(web_widget.id), origem).perform
  end

  def marca
    web_widget.reload.site_aviso_no_ar_em
  end

  it 'avisa quem administra na primeira vez, com o site no texto', :aggregate_failures do
    visita

    expect(avisos.map(&:user)).to eq([admin])
    expect(avisos.map(&:user)).not_to include(agente)
    aviso = avisos.first
    expect(aviso).to have_attributes(primary_actor: web_widget, meta: { 'site' => 'loja.com.br' })
    I18n.with_locale(:pt_BR) do
      expect(aviso.push_message_title).to eq('O chat está no ar em loja.com.br')
      expect(aviso.push_message_body).to eq('O chat está no ar em loja.com.br: toque aqui e confira quem vai responder.')
    end
    expect(aviso.push_event_data[:primary_actor]).to eq(id: web_widget.id, inbox_id: web_widget.inbox.id)
    expect(marca).to be_present
  end

  it 'não avisa de novo na segunda visita, nem depois que a pessoa apaga o aviso' do
    visita
    avisos.destroy_all
    visita

    expect(avisos).to be_empty
  end

  it 'duas visitas ao mesmo tempo: as duas leram o canal sem a marca, e só uma avisa' do
    duas = Array.new(2) { described_class.new(Channel::WebWidget.find(web_widget.id), 'https://loja.com.br') }
    duas.each(&:perform)

    expect(avisos.count).to eq(1)
  end

  it 'outro endereço não avisa nem gasta o aviso', :aggregate_failures do
    visita('https://teste-da-agencia.com')
    visita('https://naoeloja.com.br')
    expect(avisos).to be_empty
    expect(marca).to be_nil

    visita
    visita('https://teste-da-agencia.com')
    expect(avisos.count).to eq(1)
  end

  it 'aparecer numa parte do site conta, e o aviso diz qual' do
    visita('https://blog.loja.com.br')

    expect(avisos.first.meta).to eq('site' => 'blog.loja.com.br')
  end

  it 'lê o endereço gravado sem https, com maiúsculas e com caminho' do
    web_widget.update!(website_url: 'Loja.com.br/inicio')
    visita('https://www.loja.com.br')

    expect(avisos.first.meta).to eq('site' => 'loja.com.br')
  end

  it 'com a jornada nova desligada, marca sem avisar, e ligar depois não traz o aviso velho', :aggregate_failures do
    account.disable_features!('conectar_site_novo')
    visita
    expect(avisos).to be_empty
    expect(marca).to be_present

    account.enable_features!('conectar_site_novo')
    visita
    expect(avisos).to be_empty
  end

  it 'conta suspensa não avisa nem gasta o aviso', :aggregate_failures do
    account.suspended!
    visita
    expect(avisos).to be_empty
    expect(marca).to be_nil

    account.active!
    visita
    expect(avisos.count).to eq(1)
  end

  it 'canal já marcado (o que a migration fez com os antigos) não avisa' do
    web_widget.update!(site_aviso_no_ar_em: 1.day.ago)

    expect { visita }.not_to change(Notification, :count)
  end

  it 'não avisa o membro que só existe para um token de integração' do
    create(:user, :administrator, account: account).account_users.first.update!(integration: true)
    visita

    expect(avisos.map(&:user)).to eq([admin])
  end

  it 'a falha em uma pessoa não para as outras, e quem recebeu não recebe de novo', :aggregate_failures do
    outra = create(:user, :administrator, account: account)
    allow(Notification).to receive(:create!).and_wrap_original do |original, **campos|
      raise ActiveRecord::StatementInvalid, 'recusado' if campos[:user] == admin

      original.call(**campos)
    end
    visita
    visita

    expect(avisos.map(&:user)).to eq([outra])
    expect(marca).to be_present
  end

  it 'se ninguém recebeu, a marca volta e a próxima visita avisa', :aggregate_failures do
    allow(Notification).to receive(:create!).and_raise(ActiveRecord::StatementInvalid, 'recusado')
    expect { visita }.to raise_error(described_class::NinguemRecebeu)
    expect(marca).to be_nil

    allow(Notification).to receive(:create!).and_call_original
    visita
    expect(avisos.count).to eq(1)
  end

  it 'só no painel: nem push nem e-mail, mesmo ligados para o tipo' do
    preferencia = admin.notification_settings.find_by(account_id: account.id)
    preferencia.push_site_no_ar = true
    preferencia.email_site_no_ar = true
    preferencia.save!

    expect { visita }
      .to have_enqueued_job(Notification::RemoveDuplicateNotificationJob)
      .and not_have_enqueued_job(Notification::PushNotificationJob)
      .and not_have_enqueued_job(Notification::EmailNotificationJob)
  end

  it 'limpar duplicados não apaga o aviso de uma conversa com o mesmo número do canal' do
    da_conversa = create(:notification, account: account, user: admin)
    da_conversa.update_columns(primary_actor_id: web_widget.id) # rubocop:disable Rails/SkipsModelValidations
    visita
    Notification::RemoveDuplicateNotificationJob.perform_now(avisos.first)

    expect(Notification.where(id: [da_conversa.id, avisos.first.id]).count).to eq(2)
  end

  it 'apagar o canal leva o aviso junto' do
    visita
    web_widget.inbox.destroy!

    expect(avisos).to be_empty
  end

  it 'o canal apagado enquanto o aviso saía leva também o aviso que acabou de entrar' do
    nascido_no_meio = nil
    apagando = Channel::WebWidget.find(web_widget.id)
    allow(apagando).to receive(:destroy_row).and_wrap_original do |original|
      nascido_no_meio = create(:notification, account: account, user: admin, notification_type: 'site_no_ar', primary_actor: web_widget,
                                              meta: { 'site' => 'loja.com.br' })
      original.call
    end
    apagando.destroy!

    expect(nascido_no_meio).to be_present
    expect(avisos).to be_empty
  end
end
