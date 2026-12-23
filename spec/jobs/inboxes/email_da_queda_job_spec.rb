require 'rails_helper'

# #4130: um e-mail por queda. O antigo só vai a quem não recebeu o do Guia.
RSpec.describe Inboxes::EmailDaQuedaJob do
  let(:conta) { create(:account) }
  let!(:ana) { create(:user, account: conta, role: :administrator) }
  let!(:bruno) { create(:user, account: conta, role: :administrator) }
  let(:canal) { create(:channel_instagram, account: conta) }
  let(:caiu_em) { 10.minutes.ago.to_i }

  before { Redis::Alfred.set(canal.send(:reauthorization_required_key), true) }

  after { canal.reauthorized! }

  def avisado!(pessoa, inbox: canal.inbox, quando: 9.minutes.ago, assunto: 'canal_caiu', notificado: true)
    aviso = Autonomia::Guide::Aviso.create!(account: conta, user: pessoa, chave: "#{assunto}:#{SecureRandom.hex(8)}", gravidade: 'urgente',
                                            texto: 'caiu', sinal: { 'inbox_id' => inbox.id }, created_at: quando)
    Notification.create!(notification_type: :guide_alert, user: pessoa, account: conta, primary_actor: aviso) if notificado
  end

  def rodar = described_class.perform_now(canal, 'instagram_disconnect', caiu_em)

  def sai_para(*pessoas)
    have_enqueued_mail(AdministratorNotifications::ChannelNotificationsMailer, :instagram_disconnect)
      .with(canal.inbox, to: match_array(pessoas.map(&:email)))
  end

  it 'sem aviso do Guia, o e-mail antigo vai a todos os administradores' do
    expect { rodar }.to sai_para(ana, bruno)
  end

  it 'quem recebeu o aviso do Guia não recebe o antigo' do
    avisado!(ana)

    expect { rodar }.to sai_para(bruno)
  end

  it 'quem desligou o e-mail do Guia continua com o antigo' do
    [ana, bruno].each { |pessoa| avisado!(pessoa) }
    preferencia = ana.notification_settings.find_by(account: conta)
    preferencia.update!(selected_email_flags: preferencia.selected_email_flags - [:email_guide_alert])

    expect { rodar }.to sai_para(ana)
  end

  it 'o aviso urgente da mesma caixa sobre outro assunto não conta' do
    [ana, bruno].each { |pessoa| avisado!(pessoa, assunto: 'whatsapp_api_limite') }

    expect { rodar }.to sai_para(ana, bruno)
  end

  it 'o aviso cuja entrega parou antes da notificação não conta' do
    avisado!(ana)
    avisado!(bruno, notificado: false)

    expect { rodar }.to sai_para(bruno)
  end

  it 'voltou e caiu de novo durante a espera: só o e-mail da queda nova', :aggregate_failures do
    canal.reauthorized!
    canal.prompt_reauthorization!

    expect { rodar }.not_to have_enqueued_mail(AdministratorNotifications::ChannelNotificationsMailer)
    expect { described_class.perform_now(canal, 'instagram_disconnect', canal.desconectado_desde) }.to sai_para(ana, bruno)
  end

  it 'o aviso de outra caixa, ou de uma queda antiga, não conta' do
    avisado!(ana, inbox: create(:inbox, account: conta))
    avisado!(bruno, quando: 1.day.ago)

    expect { rodar }.to sai_para(ana, bruno)
  end

  it 'todos avisados pelo Guia, ou a caixa que voltou: nenhum e-mail antigo', :aggregate_failures do
    [ana, bruno].each { |pessoa| avisado!(pessoa) }
    expect { rodar }.not_to have_enqueued_mail(AdministratorNotifications::ChannelNotificationsMailer)

    Autonomia::Guide::Aviso.where(account: conta).destroy_all
    canal.reauthorized!
    expect { rodar }.not_to have_enqueued_mail(AdministratorNotifications::ChannelNotificationsMailer)
  end
end
