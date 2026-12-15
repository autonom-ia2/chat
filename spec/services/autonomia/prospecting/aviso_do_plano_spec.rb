require 'rails_helper'

# #3912 PR 4 — o aviso no sino da Prospecção: o último dia grátis e a pausa das buscas novas, uma vez por virada, só para
# quem administra e só no painel, como o da Cotação (Autonomia::Insurance::AvisoDoPlano).
RSpec.describe Autonomia::Prospecting::AvisoDoPlano do
  let(:account) { create(:account) }
  let!(:admin) { create(:user, :administrator, account: account) }
  let!(:agente_da_equipe) { create(:user, account: account, role: :agent) }
  let(:chave) { Autonomia::PlanoDeAgente::PROSPECCAO }
  let(:comeco) { Time.zone.parse('2026-12-01 15:00 UTC') }
  let(:avisos) { Notification.where(account: account, notification_type: 'prospeccao_plano') }

  before do
    Redis::Alfred.scan_each(match: 'autonomia:prospeccao:aviso_do_plano:*') { |marca| Redis::Alfred.delete(marca) }
    travel_to(comeco) do
      Autonomia::PlanosDeAgente.comecar!(account: account, agente: chave, origem: 'oferta', gratis_desde: comeco)
    end
  end

  def passada_em(dia)
    travel_to(dia) { described_class.avisar_todos }
  end

  def cobranca = Autonomia::PlanosDeAgente::Cobranca.da_prospeccao(account, user: admin)

  it 'nos dias grátis não avisa' do
    passada_em(comeco + 3.days)

    expect(avisos).to be_empty
  end

  it 'no último dia grátis avisa só quem administra, uma vez só, com o texto da Prospecção' do
    passada_em(comeco + 7.days)
    passada_em(comeco + 7.days + 1.hour)

    expect(avisos.map(&:user)).to eq([admin])
    expect(avisos.map(&:user)).not_to include(agente_da_equipe)
    aviso = avisos.first
    expect(aviso.meta).to include('situacao' => 'ultimo_dia')
    expect(aviso.primary_actor).to eq(Autonomia::PlanoDeAgente.de(account, chave))
    expect(aviso.push_message_title).to eq(I18n.t('notifications.notification_title.prospeccao_plano'))
    expect(aviso.push_message_body).to eq(I18n.t('notifications.prospeccao_plano.ultimo_dia', agente: 'x'))
  end

  it 'a pausa das buscas novas avisa no dia em que começa, e não de novo' do
    passada_em(comeco + 8.days)
    passada_em(comeco + 8.days + 2.hours)

    expect(avisos.count).to eq(1)
    expect(avisos.first.push_message_body).to eq(I18n.t('notifications.prospeccao_plano.pausa', agente: 'x'))
  end

  it 'com o OK não avisa nada' do
    travel_to(comeco + 2.days) { cobranca.aceitar(versao: cobranca.estado(administrador: true).dig('janelas', 'aceitar', 'versao')) }

    passada_em(comeco + 7.days)
    passada_em(comeco + 8.days)

    expect(avisos).to be_empty
  end

  it 'o OK tira do sino o aviso que já tinha saído, de todos que administram' do
    passada_em(comeco + 8.days)
    expect(avisos.count).to eq(1)

    travel_to(comeco + 8.days + 3.hours) do
      cobranca.aceitar(versao: cobranca.estado(administrador: true).dig('janelas', 'aceitar', 'versao'))
    end

    expect(avisos).to be_empty
  end

  it 'quem parou a cobrança escolheu a pausa: nem o último dia nem a pausa avisam' do
    travel_to(comeco + 2.days) do
      cobranca.aceitar(versao: cobranca.estado(administrador: true).dig('janelas', 'aceitar', 'versao'))
      cobranca.parar(versao: cobranca.estado(administrador: true).dig('janelas', 'parar', 'versao'))
    end

    passada_em(comeco + 7.days)
    passada_em(comeco + 8.days)

    expect(avisos).to be_empty
  end

  it 'não mexe no aviso da Cotação: a marca e o tipo são da Prospecção' do
    passada_em(comeco + 7.days)

    expect(Notification.where(account: account, notification_type: 'cotacao_plano')).to be_empty
    # Lida no dia da passada: a marca dura 3 dias, e no relógio real ela já teria vencido.
    travel_to(comeco + 7.days) { expect(Redis::Alfred.keys_count('autonomia:prospeccao:aviso_do_plano:*')).to eq(1) }
  end

  it 'só no painel: não manda push nem e-mail' do
    preferencia = admin.notification_settings.find_by(account_id: account.id)
    preferencia.push_prospeccao_plano = true
    preferencia.email_prospeccao_plano = true
    preferencia.save!
    expect(Notification::PushNotificationJob).not_to receive(:perform_later)
    expect(Notification::EmailNotificationJob).not_to receive(:perform_later)

    passada_em(comeco + 7.days)

    expect(avisos.count).to eq(1)
  end
end
