require 'rails_helper'

# #3419 — o número da caixa bloqueado pelo WhatsApp, ou a conexão parada por um problema do nosso lado. O motivo chega pelo evento
# `session.status` do motor (Webhooks::WahaStatusController), e as telas mostram o que fazer em vez do QR Code.
RSpec.describe 'Caixa WAHA bloqueada pelo WhatsApp (#3419)', type: :request do
  include_context 'with motor do whatsapp'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Carla') }
  let(:numero) { '5511900000001' }
  let(:caixa) { caixa_waha(account) }
  let(:base) { "/api/v1/accounts/#{account.id}/waha_inboxes/#{caixa.id}" }
  let(:fim) { 4.hours.from_now.change(usec: 0) }

  def evento!(status, reason = nil, recebido_em: Time.current)
    Waha::Conexoes::EstadoDaSessaoJob.perform_now(numero, status, reason, recebido_em.to_i)
  end

  def bloquear!(segundos: 4.hours.to_i)
    motor.mudar!(numero, 'FAILED')
    evento!('FAILED', { 'event' => 'TemporaryBan', 'code' => 102, 'expireSeconds' => segundos })
  end

  def connection(pessoa = admin)
    get "#{base}/connection", headers: pessoa.create_new_auth_token, as: :json
    response.parsed_body
  end

  def status_para(pessoa)
    get "#{base}/status", headers: pessoa.create_new_auth_token, as: :json
    response.parsed_body
  end

  def volta_sozinha!(desde: Time.current)
    conexao = aberta(caixa)
    Waha::Conexoes::VoltaSozinhaJob.perform_now(conexao.id, conexao.motivo, conexao.motivo_ate&.to_i, desde.to_i)
  end

  def reconectar!(**params)
    post "#{base}/reconnect", params: params, headers: admin.create_new_auth_token, as: :json
  end

  before do
    admin
    caixa
    conferir!
  end

  it 'motor de hoje, sem o evento: a caixa que falhou continua como antes' do
    motor.mudar!(numero, 'FAILED')

    expect(connection).to include('status' => 'failed')
    expect(connection).not_to have_key('banned_until')
  end

  it 'bloqueado: quem gerencia vê até quando e por quê, e pode pôr outro número; o membro vê a quem pedir' do
    freeze_time do
      bloquear!

      expect(connection).to include('status' => 'banned', 'connected' => false, 'qr' => nil, 'banned_until' => fim.to_i,
                                    'ban_cause' => 'blocked_by_users', 'can_change_number' => true, 'number_released' => false)
      expect(status_para(admin)).to include('status' => 'banned', 'banned_until' => fim.to_i, 'reconnect_via' => 'gestor')

      membro = membro_da(caixa)
      do_membro = "/api/v1/accounts/#{account.id}/waha_member_connections/#{caixa.id}/connection"
      get do_membro, headers: membro.create_new_auth_token, as: :json
      expect(response.parsed_body).to include('status' => 'banned', 'can_change_number' => false, 'ask_names' => ['Carla'])
    end
  end

  it 'a lista de caixas diz o motivo da queda, para o menu' do
    bloquear!
    aberta(caixa).update!(caiu_em: 1.hour.ago, confirmada_em: Time.current)

    get "/api/v1/accounts/#{account.id}/inboxes", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['payload'].sole).to include('waha_desconectada' => true, 'waha_motivo' => 'banned')
  end

  it 'problema do nosso lado: sem prazo nem botão de outro número' do
    motor.mudar!(numero, 'FAILED')
    evento!('FAILED', { 'event' => 'ClientOutdated' })

    expect(connection).to include('status' => 'engine_issue', 'qr' => nil)
    expect(connection).not_to have_key('can_change_number')
  end

  it 'login perdido depois do bloqueio: o motivo sai, e a tela volta ao caminho do QR Code' do
    bloquear!
    evento!('FAILED', { 'event' => 'LoggedOut', 'Reason' => 401 })

    expect(connection).to include('status' => 'failed')
  end

  it 'no fim do prazo, a sessão é reiniciada com o mesmo login, e a caixa volta sozinha' do
    bloquear!
    expect(Waha::Conexoes::VoltaSozinhaJob).to have_been_enqueued.at(aberta(caixa).motivo_ate + 2.minutes)

    travel_to(aberta(caixa).motivo_ate + 3.minutes) do
      volta_sozinha!
    end

    expect(motor.status(numero)).to eq('WORKING')
    evento!('WORKING')
    expect(connection).to include('status' => 'connected')
    expect(Waha::Conexao.where(inbox: caixa).where.not(motivo: nil)).to be_empty
  end

  it 'outro bloqueio com outro prazo: o agendamento antigo não mexe na sessão' do
    bloquear!
    antigo = aberta(caixa).motivo_ate.to_i
    bloquear!(segundos: 8.hours.to_i)

    Waha::Conexoes::VoltaSozinhaJob.perform_now(aberta(caixa).id, 'banned', antigo, Time.current.to_i)
    expect(motor.chamadas).not_to include(:restart_session)
  end

  it 'outro número: o QR Code aparece, e a caixa passa a funcionar com o número novo' do
    bloquear!

    reconectar!(other_number: true)
    expect(connection).to include('status' => 'awaiting_scan', 'qr' => "qr-de-#{numero}")

    motor.ler_qr!(numero, '5511900000007')
    expect(connection).to include('status' => 'connected', 'phone' => '5511900000007', 'wrong_phone' => true)
    expect(Waha::Conexao.where(inbox: caixa).where.not(motivo: nil).where(voltou_em: nil)).to be_empty
  end

  it 'desistiu do outro número antes de ler: a tela volta ao bloqueio, dizendo que o número não volta sozinho' do
    bloquear!
    reconectar!(other_number: true)

    reconectar!(cancel_other_number: true)
    expect(response).to have_http_status(:ok)
    expect(connection).to include('status' => 'banned', 'number_released' => true)

    # O login foi descartado: no fim do prazo não há o que reiniciar, e a tela mostra o QR Code de sempre.
    travel_to(aberta(caixa).motivo_ate + 3.minutes) do
      volta_sozinha!
      expect(motor.chamadas).not_to include(:restart_session)
      expect(connection).to include('status' => 'awaiting_scan')
    end
  end

  it 'lendo o QR Code do outro número, a tela sabe para qual celular, também depois de recarregar' do
    bloquear!
    reconectar!(other_number: true)

    expect(connection).to include('status' => 'awaiting_scan', 'other_number' => true)
  end

  it 'o motor recusou o pedido do outro número: nada muda, e a caixa continua voltando sozinha no fim do prazo' do
    bloquear!
    motor.fora = true
    reconectar!(other_number: true)
    motor.fora = false

    expect(response).to have_http_status(:service_unavailable).or have_http_status(:unprocessable_entity)
    expect(aberta(caixa).outro_numero_em).to be_nil
    expect(connection).to include('status' => 'banned', 'number_released' => false)
  end

  it 'desistiu do outro número: dá para ler o QR Code com o próprio número de novo, sem dizer que é outro' do
    bloquear!(segundos: 0)
    reconectar!(other_number: true)
    reconectar!(cancel_other_number: true)
    expect(connection).to include('status' => 'banned', 'banned_until' => nil, 'number_released' => true)

    reconectar!(same_number: true)
    expect(connection).to include('status' => 'awaiting_scan', 'same_number' => true)
    expect(connection).not_to have_key('other_number')
  end

  it 'o QR Code do outro número venceu sem ser lido: o bloqueio continua na tela' do
    bloquear!
    reconectar!(other_number: true)
    reconectar!(cancel_other_number: true)
    evento!('FAILED')

    expect(connection).to include('status' => 'banned', 'number_released' => true)
  end

  it 'a sessão voltou a pedir QR Code sem ninguém escolher: o motivo sai, e a tela mostra o QR Code' do
    bloquear!
    motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
    evento!('SCAN_QR_CODE')

    expect(connection).to include('status' => 'awaiting_scan', 'qr' => "qr-de-#{numero}")
  end

  it 'problema do nosso lado: a sessão também é religada, de hora em hora' do
    motor.mudar!(numero, 'FAILED')
    evento!('FAILED', { 'event' => 'ClientOutdated' })
    expect(Waha::Conexoes::VoltaSozinhaJob).to have_been_enqueued.with(aberta(caixa).id, 'engine_issue', nil, anything)

    volta_sozinha!
    expect(motor.status(numero)).to eq('WORKING')
  end

  it 'o mesmo motivo repetido a cada tentativa não abre outra fila de tentativas' do
    motor.mudar!(numero, 'FAILED')
    evento!('FAILED', { 'event' => 'ClientOutdated' })
    evento!('FAILED', { 'event' => 'ClientOutdated' })

    expect(Waha::Conexoes::VoltaSozinhaJob).to have_been_enqueued.once
  end

  describe 'falha sem motivo nenhum (#3449)' do
    before { Waha::Conexoes::EstadoDaSessao.com_login!(caixa.id) }
    after { Waha::Conexoes::EstadoDaSessao.com_login!(caixa.id) }

    it 'numa caixa que estava conectada é problema nosso, e a caixa volta sozinha' do
      motor.mudar!(numero, 'FAILED')
      evento!('FAILED')

      expect(connection).to include('status' => 'engine_issue', 'qr' => nil)
      expect(Waha::Conexoes::VoltaSozinhaJob).to have_been_enqueued.with(aberta(caixa).id, 'engine_issue', nil, anything)
    end

    it 'no pareamento continua o QR Code: a caixa nunca conectou' do
      nova = caixa_waha(account, numero: '5511900000002', status: 'SCAN_QR_CODE', login: nil)
      conferir!
      motor.mudar!('5511900000002', 'FAILED')
      Waha::Conexoes::EstadoDaSessaoJob.perform_now('5511900000002', 'FAILED', nil, Time.current.to_i)

      expect(aberta(nova).motivo).to be_nil
      expect(Waha::Conexoes::VoltaSozinhaJob).not_to have_been_enqueued
    end

    it 'o QR Code venceu sem ser lido, numa caixa que já conectou e perdeu o login: continua o QR Code' do
      motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
      evento!('SCAN_QR_CODE')
      motor.mudar!(numero, 'FAILED')
      evento!('FAILED')

      expect(connection).to include('status' => 'failed')
      expect(Waha::Conexoes::VoltaSozinhaJob).not_to have_been_enqueued
    end

    it 'depois de um login perdido continua o QR Code, até a caixa voltar com login' do
      motor.mudar!(numero, 'FAILED', login: nil)
      evento!('FAILED', { 'event' => 'LoggedOut' })
      evento!('FAILED')
      expect(connection).to include('status' => 'failed')

      motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
      evento!('SCAN_QR_CODE')
      motor.ler_qr!(numero, numero)
      evento!('WORKING')
      motor.mudar!(numero, 'FAILED')
      evento!('FAILED')
      expect(connection).to include('status' => 'engine_issue')
    end

    it 'se o login tinha acabado mesmo, a sessão religada pede QR Code, e a tela volta a ele' do
      motor.mudar!(numero, 'FAILED', login: nil)
      evento!('FAILED')
      expect(connection).to include('status' => 'engine_issue')

      volta_sozinha!
      expect(motor.status(numero)).to eq('SCAN_QR_CODE')
      evento!('SCAN_QR_CODE')

      expect(connection).to include('status' => 'awaiting_scan', 'qr' => "qr-de-#{numero}")
    end
  end

  it 'depois de uma semana, continua tentando uma vez por dia' do
    motor.falha_ao_religar = true
    bloquear!(segundos: 0)

    freeze_time do
      volta_sozinha!(desde: 8.days.ago)
      expect(Waha::Conexoes::VoltaSozinhaJob).to have_been_enqueued.at(1.day.from_now).with(aberta(caixa).id, 'banned', nil, anything)
    end
  end
end
