require 'rails_helper'

# #3719 PR 4 (decisão 14) — o aviso no sino do Agente de Cotação: último dia grátis e pausa, uma vez por virada, só para
# quem administra, só no painel.
RSpec.describe Autonomia::Insurance::AvisoDoPlano do
  let(:account) { create(:account) }
  let!(:admin) { create(:user, :administrator, account: account) }
  let!(:agente_da_equipe) { create(:user, account: account, role: :agent) }
  let(:chave) { Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO }
  let(:comeco) { Time.zone.parse('2026-12-01 15:00 UTC') }
  let(:avisos) { Notification.where(account: account, notification_type: 'cotacao_plano') }

  around { |example| with_modified_env(INSURANCE_QUOTING_ENABLED: 'true') { example.run } }

  before do
    Redis::Alfred.scan_each(match: 'autonomia:cotacao:aviso_do_plano:*') { |marca| Redis::Alfred.delete(marca) }
    marcar_corretora!(account)
    travel_to(comeco) do
      Autonomia::PlanosDeAgente.comecar!(account: account, agente: chave, origem: 'oferta', gratis_desde: nil)
      Autonomia::Agents::Agent.create!(account: account, name: 'Duda', agent_type: 'insurance_quote', status: :active, enabled: true)
    end
  end

  def passada_em(dia)
    travel_to(dia) { described_class.avisar_todos }
  end

  it 'nos dias grátis não avisa' do
    passada_em(comeco + 3.days)

    expect(avisos).to be_empty
  end

  it 'no último dia grátis avisa só quem administra, uma vez só, com o nome do agente' do
    passada_em(comeco + 7.days)
    passada_em(comeco + 7.days + 1.hour)

    expect(avisos.map(&:user)).to eq([admin])
    expect(avisos.map(&:user)).not_to include(agente_da_equipe)
    aviso = avisos.first
    expect(aviso.meta).to include('situacao' => 'ultimo_dia', 'agente' => 'Duda')
    expect(aviso.primary_actor).to eq(Autonomia::PlanoDeAgente.de(account, chave))
    expect(aviso.push_message_title).to eq(I18n.t('notifications.notification_title.cotacao_plano'))
    expect(aviso.push_message_body).to include('Duda')
  end

  it 'a pausa avisa no dia em que começa, e não de novo' do
    passada_em(comeco + 8.days)
    passada_em(comeco + 8.days + 2.hours)

    expect(avisos.count).to eq(1)
    expect(avisos.first.meta).to include('situacao' => 'pausa')
    expect(avisos.first.push_message_body).to eq(I18n.t('notifications.cotacao_plano.pausa', agente: 'Duda').upcase_first)
  end

  it 'a entrega que falhou tenta de novo na passada seguinte' do
    falhas = 0
    allow(Notification).to receive(:create!).and_wrap_original do |original, *args, **kwargs|
      falhas += 1
      raise ActiveRecord::ConnectionTimeoutError if falhas == 1

      original.call(*args, **kwargs)
    end

    passada_em(comeco + 7.days)
    expect(avisos).to be_empty

    passada_em(comeco + 7.days + 1.hour)
    expect(avisos.map(&:user)).to eq([admin])
  end

  it 'a pausa antiga (de antes do aviso existir) não vira aviso' do
    passada_em(comeco + 20.days)

    expect(avisos).to be_empty
  end

  it 'com o OK não avisa nada' do
    travel_to(comeco + 2.days) do
      cobranca = Autonomia::PlanosDeAgente::Cobranca.new(agent: Autonomia::Agents::Agent.last, user: admin)
      cobranca.aceitar(versao: cobranca.estado(administrador: true).dig('janelas', 'aceitar', 'versao'))
    end

    passada_em(comeco + 7.days)
    passada_em(comeco + 8.days)

    expect(avisos).to be_empty
  end

  it 'quem parou a cobrança escolheu a pausa: nem o último dia nem a pausa avisam' do
    travel_to(comeco + 2.days) do
      # Só para quem aceitou: aceita e depois para (a última linha do registro é a parada, sem aceite vigente).
      cobranca = Autonomia::PlanosDeAgente::Cobranca.new(agent: Autonomia::Agents::Agent.last, user: admin)
      cobranca.aceitar(versao: cobranca.estado(administrador: true).dig('janelas', 'aceitar', 'versao'))
      cobranca.parar(versao: cobranca.estado(administrador: true).dig('janelas', 'parar', 'versao'))
    end

    passada_em(comeco + 7.days)
    passada_em(comeco + 8.days)

    expect(avisos).to be_empty
  end

  it 'a Cotação suspensa pelo super admin não avisa' do
    Autonomia::Insurance::Config.bloquear!(account)

    passada_em(comeco + 7.days)

    expect(avisos).to be_empty
  end

  it 'só no painel: não manda push nem e-mail' do
    # Mesmo com push e e-mail ligados para o tipo, nada sai fora do painel.
    preferencia = admin.notification_settings.find_by(account_id: account.id)
    preferencia.push_cotacao_plano = true
    preferencia.email_cotacao_plano = true
    preferencia.save!
    expect(Notification::PushNotificationJob).not_to receive(:perform_later)
    expect(Notification::EmailNotificationJob).not_to receive(:perform_later)

    passada_em(comeco + 7.days)

    expect(avisos.count).to eq(1)
  end
end
