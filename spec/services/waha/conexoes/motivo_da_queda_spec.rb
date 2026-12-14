require 'rails_helper'

RSpec.describe Waha::Conexoes::MotivoDaQueda do
  let(:agora) { Time.zone.parse('2026-12-06 12:00:00') }

  def ler(reason)
    described_class.ler(reason, recebido_em: agora)
  end

  it 'bloqueio temporário saneado pelo motor: até quando e por quê' do
    expect(ler({ 'event' => 'TemporaryBan', 'code' => 102, 'expireSeconds' => 3600 }))
      .to eq(motivo: 'banned', ate: agora + 1.hour, causa: 'blocked_by_users')
  end

  it 'bloqueio temporário no formato bruto do whatsmeow (Expire em nanossegundos)' do
    expect(ler({ 'event' => 'TemporaryBan', 'Code' => 101, 'Expire' => 7_200_000_000_000 }))
      .to eq(motivo: 'banned', ate: agora + 2.hours, causa: 'too_many_people')
  end

  it 'bloqueio sem prazo nem motivo conhecido' do
    expect(ler({ 'event' => 'TemporaryBan', 'code' => 999, 'expireSeconds' => 0 })).to eq(motivo: 'banned', ate: nil, causa: nil)
  end

  it 'falha de conexão 402 é bloqueio; 401, 403 e 406 são login perdido; o resto é do nosso lado' do
    expect(ler({ 'event' => 'ConnectFailure', 'reason' => 402 })).to eq(motivo: 'banned')
    [401, 403, 406].each { |codigo| expect(ler({ 'event' => 'ConnectFailure', 'Reason' => codigo })).to be_nil }
    [405, 413, 500, nil].each { |codigo| expect(ler({ 'event' => 'ConnectFailure', 'reason' => codigo })).to eq(motivo: 'engine_issue') }
  end

  it 'motor desatualizado, conexão substituída e erro de CAT: problema do nosso lado, que QR Code não resolve' do
    %w[ClientOutdated StreamReplaced CATRefreshError].each do |evento|
      expect(ler({ 'event' => evento })).to eq(motivo: 'engine_issue')
    end
  end

  it 'login perdido e o que o painel não conhece: sem motivo' do
    expect(ler({ 'event' => 'LoggedOut', 'Reason' => 401 })).to be_nil
    expect(ler({ 'event' => 'Outro' })).to be_nil
    expect(ler(nil)).to be_nil
    expect(ler('TemporaryBan')).to be_nil
  end
end
