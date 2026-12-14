require 'rails_helper'

# #3326 — a conferência de 10 em 10 minutos: quem caiu, quem voltou, e o aviso de cada queda.
describe Waha::Conexoes::Conferencia do
  include_context 'with motor do whatsapp'

  let(:account) { create(:account, locale: 'pt_BR', reporting_timezone: 'America/Sao_Paulo') }
  let!(:admin) { create(:user, account: account, role: :administrator, name: 'Carla') }
  let!(:caixa) { caixa_waha(account) }
  let!(:membro) { membro_da(caixa, name: 'Bruno') }
  let(:numero) { '5511900000001' }
  let(:avisos) { Notification.where(notification_type: 'whatsapp_conexao').order(:id) }

  before { travel_to(Time.zone.parse('2026-12-02 17:05:00 UTC')) }

  # Lido a cada chamada, e não uma vez só por teste.
  def emails
    ActiveJob::Base.queue_adapter.enqueued_jobs.select { |job| job['job_class'] == 'ActionMailer::MailDeliveryJob' }
  end

  def dez_minutos_depois
    travel(10.minutes)
    conferir!
  end

  # Vista conectada uma vez, e depois fora em duas conferências.
  def derrubar!
    conferir!
    motor.mudar!(numero, 'FAILED', login: nil)
    2.times { dez_minutos_depois }
  end

  it 'faz um pedido só ao motor e registra quem está conectado, sem avisar' do
    caixa_waha(account, numero: '5511900000002')
    conferir!

    expect(motor.chamadas).to eq([:list_sessions])
    expect(aberta(caixa)).to have_attributes(conectada_em: Time.current, caiu_em: nil, confirmada_em: nil)
    expect(avisos).to be_empty
  end

  it 'uma falha só não é queda' do
    conferir!
    motor.mudar!(numero, 'FAILED')
    dez_minutos_depois
    expect(aberta(caixa)).to have_attributes(caiu_em: Time.current, confirmada_em: nil)

    motor.mudar!(numero, 'WORKING')
    dez_minutos_depois
    expect(aberta(caixa)).to have_attributes(conectada_em: Time.current, caiu_em: nil)
    expect(Waha::Conexao.where(inbox: caixa).count).to eq(1)
    expect([avisos.count, emails.size]).to eq([0, 0])
  end

  it 'duas conferências coladas não confirmam a queda' do
    conferir!
    motor.mudar!(numero, 'FAILED')
    dez_minutos_depois
    travel(1.minute)
    conferir!

    expect(aberta(caixa).confirmada_em).to be_nil
  end

  it 'na queda confirmada, avisa uma vez cada membro e administrador, no sino e por e-mail' do
    derrubar!
    expect(aberta(caixa)).to have_attributes(caiu_em: 10.minutes.ago, confirmada_em: Time.current, avisada_em: Time.current)
    expect(avisos.map(&:user)).to contain_exactly(admin, membro)
    expect(avisos.first.push_message_body).to eq('Vendas Centro: desconectado desde 2/12, às 14h15. Mensagens de clientes não chegam aqui.')
    expect(emails.size).to eq(2)

    3.times { dez_minutos_depois }
    expect([avisos.count, emails.size]).to eq([2, 2])
  end

  it 'quem é membro e administrador recebe um aviso só, e outra pessoa da conta não recebe' do
    create(:inbox_member, user: admin, inbox: caixa)
    create(:user, account: account, role: :agent)
    derrubar!

    expect(avisos.map(&:user)).to contain_exactly(admin, membro)
  end

  it 'conta suspensa não recebe nada, e e-mail não confirmado não recebe e-mail' do
    membro.update!(confirmed_at: nil)
    account.update!(status: :suspended)
    derrubar!
    expect([avisos.count, emails.size]).to eq([0, 0])

    account.update!(status: :active)
    dez_minutos_depois
    expect([avisos.count, emails.size]).to eq([2, 1])
  end

  it 'lembra uma vez só, 24 horas depois do aviso' do
    derrubar!
    travel(23.hours)
    conferir!
    expect(avisos.count).to eq(2)

    travel(1.hour)
    conferir!
    expect(avisos.count).to eq(4)
    expect(avisos.last.push_message_body)
      .to eq('Vendas Centro: continua desconectado, desde 2/12, às 14h15. Mensagens de clientes não chegam aqui.')

    travel(48.hours)
    conferir!
    expect([avisos.count, emails.size]).to eq([4, 4])
  end

  it 'na volta, registra o fim, abre outro período e tira o aviso dos não lidos, sem aviso novo' do
    derrubar!
    caiu = aberta(caixa)
    motor.mudar!(numero, 'WORKING', login: numero)
    dez_minutos_depois

    expect(caiu.reload.voltou_em).to eq(Time.current)
    expect(aberta(caixa)).to have_attributes(conectada_em: Time.current, caiu_em: nil)
    expect(avisos.reload.map(&:read_at)).to all(be_present)
    expect(avisos.first.push_message_body).to eq('Vendas Centro: reconectado em 2/12, às 14h35.')
    expect([avisos.count, emails.size]).to eq([2, 2])
  end

  it 'a queda seguinte é outra, com aviso próprio' do
    derrubar!
    motor.mudar!(numero, 'WORKING', login: numero)
    dez_minutos_depois
    motor.mudar!(numero, 'STOPPED')
    2.times { dez_minutos_depois }

    expect(avisos.count).to eq(4)
    expect(Waha::Conexao.where(inbox: caixa).count).to eq(2)
  end

  it 'caixa que já estava fora no lançamento, e a nova esperando o primeiro QR Code, nunca avisam' do
    motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
    conferir!
    5.times { dez_minutos_depois }
    travel(30.hours)
    conferir!

    expect(aberta(caixa)).to have_attributes(conectada_em: nil, confirmada_em: be_present, avisada_em: nil, desde: nil)
    expect(avisos).to be_empty
  end

  it 'a caixa parada esperando o IP da Webshare não é queda: o menu não acende "não conectado" (#3451)' do
    motor.mudar!(numero, 'STOPPED', login: nil)
    WhatsappProxy::Assignment.create!(session_name: numero, account_id: account.id, pool: 'datacenter', assigned_at: Time.current)

    with_modified_env(WHATSAPP_PROXY_ENABLED: 'true') do
      conferir!
      2.times { dez_minutos_depois }
    end

    expect(Waha::Conexao.where(inbox: caixa).where.not(caiu_em: nil)).to be_empty
    expect(avisos).to be_empty
  end

  it 'atribuição pendente com o celular desvinculado continua sendo queda, com aviso (#3451)' do
    conferir!
    WhatsappProxy::Assignment.create!(session_name: numero, account_id: account.id, pool: 'datacenter', assigned_at: Time.current)
    motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)

    with_modified_env(WHATSAPP_PROXY_ENABLED: 'true') { 2.times { dez_minutos_depois } }

    expect(aberta(caixa)).to have_attributes(confirmada_em: be_present, avisada_em: be_present)
    expect(avisos.count).to eq(2)
  end

  it 'a caixa que já tinha caído e ficou parada esperando o IP não recebe o lembrete (#3451)' do
    derrubar!
    WhatsappProxy::Assignment.create!(session_name: numero, account_id: account.id, pool: 'datacenter', assigned_at: Time.current)
    motor.mudar!(numero, 'STOPPED', login: nil)

    with_modified_env(WHATSAPP_PROXY_ENABLED: 'true') do
      travel(25.hours)
      conferir!
    end

    expect(aberta(caixa).lembrada_em).to be_nil
    expect([avisos.count, emails.size]).to eq([2, 2])
  end

  it 'no dia do lançamento, várias caixas já fora ou sem sessão no motor: só registra, e só avisa a queda que vier depois' do
    fora = { 2 => 'FAILED', 3 => 'STOPPED', 4 => 'FAILED', 5 => 'SCAN_QR_CODE' }
           .map { |fim, status| caixa_waha(account, numero: "551190000000#{fim}", status: status) }
    sem_sessao = Array.new(2) do |i|
      create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => "551190000001#{i}" }).inbox
    end
    conferir!
    expect(fora.map { |inbox| aberta(inbox).conectada_em }).to all(be_nil)

    dez_minutos_depois
    travel(25.hours)
    conferir!
    expect((fora + sem_sessao).map { |inbox| aberta(inbox) }).to all(have_attributes(queda?: true, desde: nil, avisada_em: nil))
    expect([avisos.count, emails.size]).to eq([0, 0])

    derrubar!
    expect(avisos.map { |aviso| aviso.primary_actor.inbox }.uniq).to eq([caixa])
    expect([avisos.count, emails.size]).to eq([2, 2])
  end

  describe 'duas caixas na mesma sessão' do
    let!(:irma) { caixa_irma(caixa, nome: 'Vendas Antiga') }
    let!(:so_da_irma) { membro_da(irma, name: 'Davi') }

    before { create(:inbox_member, inbox: irma, user: membro) }

    it 'cada pessoa recebe um aviso só, e um lembrete só, mesmo sendo membro das duas' do
      derrubar!
      expect([caixa, irma].map { |inbox| aberta(inbox) }).to all(have_attributes(queda?: true, avisada_em: Time.current))
      expect(avisos.map(&:user)).to contain_exactly(admin, membro, so_da_irma)
      expect(emails.size).to eq(3)

      travel(24.hours)
      conferir!
      expect([avisos.reload.size, emails.size]).to eq([6, 6])
      expect(avisos.map(&:user).tally.values).to all(eq(2))
    end

    it 'quem é membro de uma só recebe o aviso da caixa dele' do
      derrubar!

      expect(avisos.find_by(user: so_da_irma).primary_actor.inbox).to eq(irma)
    end

    it 'na volta, as duas saem da queda, e as rodadas seguintes não avisam de novo' do
      derrubar!
      motor.mudar!(numero, 'WORKING', login: numero)
      3.times { dez_minutos_depois }

      expect([caixa, irma].map { |inbox| aberta(inbox) }).to all(have_attributes(queda?: false, caiu_em: nil, avisada_em: nil))
      expect(avisos.map(&:read_at)).to all(be_present)
      expect([avisos.count, emails.size]).to eq([3, 3])
    end

    it 'sessão que já estava fora no lançamento não avisa por nenhuma das duas' do
      motor.mudar!(numero, 'FAILED')
      3.times { dez_minutos_depois }

      expect([avisos.count, emails.size]).to eq([0, 0])
    end

    it 'contam como uma só para saber se a queda é do servidor' do
      outra = caixa_waha(account, numero: '5511900000002')
      conferir!
      [numero, '5511900000002'].each { |sessao| motor.mudar!(sessao, 'FAILED') }
      2.times { dez_minutos_depois }

      expect([caixa, irma, outra].map { |inbox| aberta(inbox) }).to all(have_attributes(queda?: true))
    end
  end

  it 'não mexe na caixa que ainda está sendo criada; a que não está na lista do motor fica fora (#3407)' do
    caixa.channel.update!(additional_attributes: caixa.channel.additional_attributes.merge(Waha::InboxProvisioner::PENDING_KEY => true))
    sem_sessao = create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => '5511900000009' }).inbox
    caixa_waha(account, numero: '5511900000002')
    conferir!

    expect(Waha::Conexao.where(inbox: caixa)).to be_empty
    expect(aberta(sem_sessao)).to have_attributes(conectada_em: nil, caiu_em: Time.current)
  end

  it 'a sessão que some do motor depois de vista conectada é queda, com aviso, como as outras (#3407)' do
    caixa_waha(account, numero: '5511900000002')
    conferir!
    motor.apagar!(numero)
    dez_minutos_depois
    expect(aberta(caixa)).to have_attributes(caiu_em: Time.current, confirmada_em: nil)

    dez_minutos_depois
    expect(aberta(caixa)).to have_attributes(confirmada_em: Time.current, avisada_em: Time.current)
    expect(avisos.map(&:user)).to contain_exactly(admin, membro)
  end

  it 'a caixa antiga cuja sessão já tinha sumido avisa já, com a data da última vez que foi vista conectada (#3407)' do
    caixa_waha(account, numero: '5511900000002')
    Waha::Conexao.create!(account: account, inbox: caixa, conectada_em: 3.weeks.ago)
    motor.apagar!(numero)
    conferir!

    expect(aberta(caixa)).to have_attributes(desde: 3.weeks.ago, confirmada_em: Time.current, avisada_em: Time.current)
    expect(avisos.map(&:user)).to contain_exactly(admin, membro)
  end

  it 'três sessões sumindo juntas são o servidor, mesmo com a maioria conectada, e ninguém é avisado (#3407)' do
    outras = (2..8).map { |fim| caixa_waha(account, numero: "551190000000#{fim}") }
    conferir!
    [caixa, *outras.first(2)].each { |inbox| motor.apagar!(inbox.channel.additional_attributes['session']) }
    2.times { dez_minutos_depois }

    expect(aberta(caixa)).to have_attributes(caiu_em: be_present, confirmada_em: nil)
    expect([avisos.count, emails.size]).to eq([0, 0])
  end

  it 'guarda que o número da caixa foi trocado, e esquece quando o certo volta' do
    motor.mudar!(numero, 'WORKING', login: '5521911112222')
    conferir!
    expect(Waha::Conexoes::NumeroTrocado.trocado?(caixa.id)).to be(true)

    motor.mudar!(numero, 'FAILED', login: nil)
    dez_minutos_depois
    expect(Waha::Conexoes::NumeroTrocado.trocado?(caixa.id)).to be(true)

    motor.mudar!(numero, 'WORKING', login: numero)
    dez_minutos_depois
    expect(Waha::Conexoes::NumeroTrocado.trocado?(caixa.id)).to be(false)
  end

  it 'o erro de uma caixa não para as outras' do
    outra = caixa_waha(account, numero: '5511900000002')
    conferir!
    allow(Waha::Conexao).to receive(:aberta_da).and_call_original
    Waha::Conexao.where(inbox: caixa).delete_all
    allow(Waha::Conexao).to receive(:aberta_da).with(caixa).and_raise(ActiveRecord::StatementInvalid, 'x')
    motor.mudar!('5511900000002', 'FAILED')
    dez_minutos_depois

    expect(aberta(outra).caiu_em).to eq(Time.current)
  end

  describe 'servidor do WhatsApp' do
    let!(:outras) { %w[5511900000002 5511900000003 5511900000004].map { |outro| caixa_waha(account, numero: outro) } }
    let(:todas) { [caixa, *outras] }

    def todas_em!(status)
      todas.each { |inbox| motor.mudar!(inbox.channel.additional_attributes['session'], status) }
    end

    it 'fora do ar não confirma nem avisa ninguém, e a contagem recomeça quando ele volta' do
      conferir!
      motor.mudar!(numero, 'FAILED')
      dez_minutos_depois
      motor.fora = true
      dez_minutos_depois
      expect(aberta(caixa).caiu_em).to be_nil

      motor.fora = false
      dez_minutos_depois
      expect(aberta(caixa)).to have_attributes(caiu_em: Time.current, confirmada_em: nil)
      expect(avisos).to be_empty
    end

    it 'reinício do motor: muitas caem juntas, ninguém é avisado, e elas voltam' do
      conferir!
      todas_em!('STOPPED')
      3.times { dez_minutos_depois }
      expect(Waha::Conexao.where.not(confirmada_em: nil)).to be_empty

      todas_em!('WORKING')
      dez_minutos_depois
      expect([avisos.count, emails.size]).to eq([0, 0])
      expect(Waha::Conexao.where.not(voltou_em: nil).count).to eq(4)
    end

    it 'as que não voltam em uma hora são queda de verdade: ganham sinal e aviso' do
      conferir!
      todas_em!('STOPPED')
      6.times { dez_minutos_depois }
      expect(Waha::Conexao.where.not(confirmada_em: nil)).to be_empty

      2.times { dez_minutos_depois }
      expect(todas.map { |inbox| aberta(inbox) }).to all(have_attributes(queda?: true, avisada_em: be_present))
      expect([avisos.count, emails.size]).to eq([5, 5])
    end

    it 'depois do reinício, quem ficou fora é avisado' do
      conferir!
      todas_em!('STOPPED')
      dez_minutos_depois
      todas_em!('WORKING')
      motor.mudar!(numero, 'FAILED')
      3.times { dez_minutos_depois }

      expect(avisos.map { |aviso| aviso.primary_actor.inbox }.uniq).to eq([caixa])
    end

    it 'uma caixa caindo entre quatro é queda dela, e não do servidor' do
      derrubar!

      expect(avisos.count).to eq(2)
    end
  end

  # Um membro começou a reconectar e o conector ficou desligado (Waha::Conexoes::Reconexao).
  describe 'conector desligado' do
    before do
      conferir!
      motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
      motor.apps["app_#{numero}"]['enabled'] = false
      aberta(caixa).update!(conector_desligado_em: Time.current, caiu_em: Time.current)
    end

    it 'número certo conectado: liga o conector, e a linha só fecha na conferência seguinte' do
      motor.ler_qr!(numero, numero)
      dez_minutos_depois
      expect(motor.ligado?("app_#{numero}")).to be(true)
      expect(aberta(caixa)).to have_attributes(conector_desligado_em: nil, caiu_em: be_present)

      dez_minutos_depois
      expect(aberta(caixa)).to have_attributes(conectada_em: Time.current, caiu_em: nil)
    end

    it 'número errado: desconecta, mantém desligado e a caixa continua caída, com aviso' do
      motor.ler_qr!(numero, '5521911112222')
      dez_minutos_depois

      expect(motor.status(numero)).to eq('SCAN_QR_CODE')
      expect(motor.ligado?("app_#{numero}")).to be(false)
      expect(aberta(caixa)).to have_attributes(conector_desligado_em: be_present, confirmada_em: be_present)
      expect(avisos.count).to eq(2)
    end

    it 'ninguém leu o QR Code: fica desligado, e a caixa continua caída' do
      motor.mudar!(numero, 'FAILED')
      3.times { dez_minutos_depois }

      expect(motor.ligado?("app_#{numero}")).to be(false)
      expect(aberta(caixa)).to have_attributes(conector_desligado_em: be_present, confirmada_em: be_present)
    end

    it 'o motor não conseguiu religar o conector: tenta de novo na próxima' do
      motor.ler_qr!(numero, numero)
      motor.app_nao_grava = true
      dez_minutos_depois
      expect(aberta(caixa).conector_desligado_em).to be_present

      motor.app_nao_grava = false
      dez_minutos_depois
      expect(aberta(caixa).conector_desligado_em).to be_nil
    end
  end

  it 'o job não roda sem o motor configurado, nem duas vezes ao mesmo tempo' do
    Waha::Conexoes::ConferirJob.perform_now
    expect(motor.chamadas).to eq([:list_sessions])

    Redis::Alfred.set(Waha::Conexoes::ConferirJob::TRAVA, '1', ex: 60)
    Waha::Conexoes::ConferirJob.perform_now
    Redis::Alfred.delete(Waha::Conexoes::ConferirJob::TRAVA)
    with_modified_env(WAHA_API_KEY: '') { Waha::Conexoes::ConferirJob.perform_now }
    expect(motor.chamadas).to eq([:list_sessions])
  end
end
