require 'rails_helper'

# #3326 — o membro da caixa reconecta o WhatsApp dela: só o celular da caixa volta a falar com o painel.
describe Waha::Conexoes::Reconexao do
  include_context 'with motor do whatsapp'

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:numero) { '5511990000001' }
  let(:app_id) { "app_#{numero}" }
  let!(:caixa) { caixa_waha(account, numero: numero) }
  let(:bruno) { membro_da(caixa, name: 'Bruno') }
  let(:ana) { membro_da(caixa, name: 'Ana') }
  let(:pedido) { Waha::Conexoes::Pedido.new(caixa.id) }

  before { conferir! }

  def pedir!(pessoa = bruno)
    described_class.new(Inbox.find(caixa.id)).pedir!(pessoa)
  end

  # Um passo do acompanhamento, com a mesma leitura que o job faz.
  def passo!(id = pedido.atual['id'])
    Waha::Conexoes::AcompanharReconexaoJob.perform_now(caixa.id, id)
  end

  def tela
    Waha::Conexoes::Situacao.new(Inbox.find(caixa.id)).json
  end

  # A sessão perdeu o login: o membro pediu, e o QR Code apareceu.
  def mostrar_qr!
    motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
    pedir!
  end

  describe 'sem QR Code' do
    it 'sessão parada volta com o login que já tinha, sem logout e sem tocar no conector' do
      motor.mudar!(numero, 'STOPPED')
      pedir!
      passo!

      expect(motor.chamadas).to include(:start_session)
      expect(motor.chamadas).not_to include(:logout_session, :update_app, :qr_value)
      expect(tela).to include(status: 'connected', connected: true, qr: nil, wrong_phone: false)
      expect(pedido.atual).to be_nil
      queda = Waha::Conexao.where(inbox: caixa).order(:id).first
      expect(queda).to have_attributes(voltou_em: be_present, reconectada_por: bruno)
      expect(Waha::Conexoes::Textos.new(queda).sino).to start_with('Vendas Centro: reconectado por Bruno em ')
    end

    it 'sessão que falhou é reiniciada, porque ligar de novo não faz nada nela' do
      motor.mudar!(numero, 'FAILED')
      pedir!
      passo!

      expect(motor.chamadas).to include(:restart_session)
      expect(motor.chamadas).not_to include(:logout_session, :update_app)
      expect(tela[:status]).to eq('connected')
    end

    it 'sessão que perdeu a internet e ficou ligando sem fim é reiniciada, com o login que já tinha' do
      motor.mudar!(numero, 'STARTING')
      expect(tela[:status]).to eq('disconnected')
      pedir!
      passo!

      expect(motor.chamadas).to include(:restart_session)
      expect(motor.chamadas).not_to include(:logout_session, :update_app)
      expect(tela[:status]).to eq('connected')
    end

    it 'continuou ligando: outro toque só recomeça depois de um minuto' do
      freeze_time
      motor.mudar!(numero, 'STARTING')
      pedir!
      motor.mudar!(numero, 'STARTING')
      id = pedido.atual['id']
      pedir!
      expect(pedido.atual['id']).to eq(id)
      expect(tela[:status]).to eq('connecting')

      travel(61.seconds)
      pedir!
      expect(pedido.atual['id']).not_to eq(id)
    end
  end

  describe 'caixa sem conector no motor' do
    let(:admin) { create(:user, account: account, role: :administrator) }

    it 'o membro não consegue, e a caixa não fica marcada' do
      motor.apps.delete(app_id)
      motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)

      expect { pedir! }.to raise_error(described_class::Recusa, 'connector_mismatch')
      expect(aberta(caixa).conector_desligado_em).to be_nil
      expect(motor.chamadas).not_to include(:logout_session)
    end

    it 'o conector sumiu com a caixa já marcada: quem gerencia reconecta, e a marca sai' do
      mostrar_qr!
      motor.apps.delete(app_id)
      Waha::Conexoes::PorQuemGerencia.new(caixa).reconectar!(admin)

      expect(aberta(caixa).conector_desligado_em).to be_nil
      expect(motor.status(numero)).to eq('SCAN_QR_CODE')
    end
  end

  # #3349: o conector registrado na caixa precisa ser o dela, e o único ligado na sessão.
  describe 'configuração que não confere' do
    let(:outra) { caixa_waha(account, numero: '5511900000002', nome: 'Suporte') }
    let(:app_da_outra) { 'app_5511900000002' }

    def registrar_app!(app_id)
      caixa.channel.update!(additional_attributes: caixa.channel.additional_attributes.merge('app_id' => app_id))
    end

    def recusado_sem_mexer!
      motor.chamadas.clear
      recusado!
      expect(motor.chamadas & %i[update_app logout_session restart_session start_session qr_value]).to be_empty
      expect(aberta(caixa)).to have_attributes(conector_desligado_em: nil, reconectada_por: nil)
      expect(pedido.atual).to be_nil
    end

    def recusado!
      expect { pedir! }.to raise_error(described_class::Recusa, 'connector_mismatch')
    end

    it 'o conector registrado é de outra sessão: nem religa nem mostra QR Code, e o conector da outra caixa não muda' do
      outra
      registrar_app!(app_da_outra)
      %w[SCAN_QR_CODE STOPPED FAILED].each do |status|
        motor.mudar!(numero, status, login: nil)
        recusado_sem_mexer!
      end
      expect([motor.ligado?(app_da_outra), motor.ligado?(app_id)]).to eq([true, true])
    end

    it 'o conector está na sessão, mas aponta para outra caixa' do
      motor.apps[app_id]['config'].merge!('inboxId' => outra.id, 'inboxIdentifier' => outra.channel.identifier)
      motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)

      recusado_sem_mexer!
      expect(motor.ligado?(app_id)).to be(true)
    end

    it 'há outro conector ligado na sessão, sem caixa no painel: ele continuaria levando mensagens' do
      motor.criar_app!('app_sem_caixa', numero, outra)
      motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
      recusado_sem_mexer!

      motor.apps['app_sem_caixa']['enabled'] = false
      pedir!
      expect(tela[:status]).to eq('awaiting_scan')
    end

    it 'mudou no meio do pedido: o QR Code não aparece, e o conector da outra caixa não é desligado' do
      outra
      motor.mudar!(numero, 'STOPPED', login: nil)
      pedir!
      registrar_app!(app_da_outra)

      expect { passo! }.not_to have_enqueued_job(Waha::Conexoes::AcompanharReconexaoJob)
      expect(motor.chamadas).not_to include(:update_app, :logout_session)
      expect(tela).to include(status: 'disconnected', qr: nil)
      recusado!
    end

    it 'quem gerencia assumiu no meio do passo recusado: o pedido dele continua' do
      motor.mudar!(numero, 'STOPPED', login: nil)
      pedir!
      allow(motor).to receive(:list_apps) do
        pedido.abrir!(Waha::Conexoes::Pedido::GESTOR)
        []
      end
      passo!

      expect(pedido.atual).to include('papel' => Waha::Conexoes::Pedido::GESTOR)
    end

    it 'na hora de ligar de volta, o conector de outra caixa não é ligado' do
      outra
      mostrar_qr!
      motor.apps[app_da_outra]['enabled'] = false
      registrar_app!(app_da_outra)
      motor.ler_qr!(numero, numero)
      passo!

      expect(motor.ligado?(app_da_outra)).to be(false)
      expect(tela).to include(status: 'disconnected', connected: false)
      expect(aberta(caixa).conector_desligado_em).to be_present
    end

    it 'quem gerencia tentou e o motor não respondeu na conferência: o pedido do membro continua' do
      mostrar_qr!
      id = pedido.atual['id']
      allow(motor).to receive(:list_apps).and_raise(Waha::Client::Error, 'x')
      expect { Waha::Conexoes::PorQuemGerencia.new(caixa).reconectar!(bruno) }.to raise_error(Waha::Client::Error)

      expect(pedido.atual['id']).to eq(id)
      expect(tela[:status]).to eq('awaiting_scan')
    end

    it 'a conferência passou do limite: é falta de resposta, e não configuração errada' do
      motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
      allow(motor).to receive(:list_apps).and_raise(Waha::Client::Timeout, 'x')

      expect { pedir! }.to raise_error(described_class::Recusa, 'engine_unavailable')
      expect(aberta(caixa).conector_desligado_em).to be_nil
    end

    it 'o log leva só o id da caixa' do
      allow(Rails.logger).to receive(:error)
      motor.apps.delete(app_id)
      motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
      expect { pedir! }.to raise_error(described_class::Recusa)

      expect(Rails.logger).to have_received(:error).once.with("[waha][conexao] configuração da caixa não confere inbox=#{caixa.id}")
    end
  end

  describe 'com QR Code, quando o login não vale mais' do
    it 'desliga o conector e confirma antes de gerar o QR Code' do
      motor.mudar!(numero, 'STOPPED', login: nil)
      pedir!
      expect(motor.status(numero)).to eq('SCAN_QR_CODE')
      expect(tela).to include(status: 'connecting', qr: nil)

      motor.chamadas.clear
      passo!
      expect(motor.chamadas.index(:update_app)).to be < motor.chamadas.index(:logout_session)
      expect(motor.ligado?(app_id)).to be(false)
      expect(tela).to include(status: 'awaiting_scan', qr: "qr-de-#{numero}", phone: numero)
    end

    it 'preserva o resto da configuração do conector, ao desligar e ao ligar' do
      antes = motor.apps[app_id].deep_dup
      mostrar_qr!
      expect(motor.apps[app_id]).to eq(antes.merge('enabled' => false))

      motor.ler_qr!(numero, numero)
      passo!
      expect(motor.apps[app_id]).to eq(antes)
    end

    it 'o conector não confirmou desligado: o QR Code não aparece, e o próximo passo tenta de novo' do
      motor.mudar!(numero, 'STOPPED', login: nil)
      pedir!
      motor.app_nao_grava = true
      passo!
      expect(motor.chamadas).not_to include(:logout_session)
      expect(tela).to include(status: 'connecting', qr: nil)

      motor.app_nao_grava = false
      passo!
      expect(tela[:status]).to eq('awaiting_scan')
    end

    it 'o celular da caixa: liga o conector, e só então a caixa aparece conectada' do
      mostrar_qr!
      motor.ler_qr!(numero, '551190000001')
      expect(tela).to include(status: 'connecting', connected: false)

      passo!
      expect(motor.ligado?(app_id)).to be(true)
      expect(motor.status(numero)).to eq('WORKING')
      expect(tela).to include(status: 'connected', connected: true)
      expect(aberta(caixa)).to have_attributes(conector_desligado_em: nil, caiu_em: nil)
    end

    it 'o conector não voltou: a caixa continua desconectada, e o próximo passo tenta de novo' do
      mostrar_qr!
      motor.ler_qr!(numero, numero)
      motor.app_nao_grava = true
      passo!
      expect(tela).to include(status: 'connecting', connected: false)
      expect(aberta(caixa).conector_desligado_em).to be_present

      motor.app_nao_grava = false
      passo!
      expect(tela[:status]).to eq('connected')
    end

    it 'outro celular: desconecta na hora, mantém o conector desligado e a tela diz qual é o número da caixa' do
      mostrar_qr!
      motor.ler_qr!(numero, '5521911112222')
      passo!

      expect(motor.status(numero)).to eq('SCAN_QR_CODE')
      expect(motor.ligado?(app_id)).to be(false)
      expect(tela).to include(status: 'disconnected', connected: false, wrong_phone: true, phone: numero, qr: nil)

      pedir!
      expect(tela).to include(status: 'awaiting_scan', wrong_phone: false)
    end

    it 'o QR Code venceu: a tela diz, o acompanhamento para, e o próximo toque gera outro' do
      mostrar_qr!
      motor.mudar!(numero, 'FAILED', login: nil)
      expect(tela[:status]).to eq('failed')

      id = pedido.atual['id']
      expect { passo!(id) }.not_to have_enqueued_job(Waha::Conexoes::AcompanharReconexaoJob)
      pedir!
      expect(tela[:status]).to eq('awaiting_scan')
    end
  end

  describe 'uma reconexão por caixa por vez' do
    it 'o segundo membro acompanha o pedido do primeiro' do
      mostrar_qr!
      id = pedido.atual['id']
      motor.chamadas.clear
      pedir!(ana)

      expect(motor.chamadas).not_to include(:logout_session, :restart_session, :update_app)
      expect(pedido.atual['id']).to eq(id)
      expect(aberta(caixa).reconectada_por).to eq(bruno)
    end

    it 'dois toques ao mesmo tempo: só um mexe na sessão' do
      motor.mudar!(numero, 'STOPPED')
      Redis::Alfred.set("waha:conexoes:trava:#{caixa.id}", '1', ex: 60)
      pedir!
      Redis::Alfred.delete("waha:conexoes:trava:#{caixa.id}")

      expect(motor.chamadas).not_to include(:start_session)
    end

    it 'enquanto quem gerencia reconecta, o membro espera, não vê o QR Code e sabe quem está conectando (#3407 E14)' do
      motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
      Waha::Conexoes::PorQuemGerencia.new(caixa).reconectar!(create(:user, account: account, role: :administrator, display_name: 'Carla'))

      expect { pedir! }.to raise_error(described_class::Recusa, 'reconnect_in_progress')
      expect(tela).to include(status: 'connecting', qr: nil, other_person: 'Carla')
    end

    it 'sem o nome de quem gerencia, a tela diz só que alguém está conectando' do
      motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
      Waha::Conexoes::Pedido.new(caixa.id).abrir!(Waha::Conexoes::Pedido::GESTOR)

      expect(tela).to include(status: 'connecting', qr: nil, other_person: '')
    end

    it 'quem gerencia terminou de conectar: a tela não fala mais da outra pessoa' do
      Waha::Conexoes::Pedido.new(caixa.id).abrir!(Waha::Conexoes::Pedido::GESTOR, nome: 'Carla')

      expect(tela).to include(status: 'connected')
      expect(tela).not_to have_key(:other_person)
    end

    it 'quem gerencia assume no meio: o conector volta, e o pedido do membro para' do
      mostrar_qr!
      id = pedido.atual['id']
      Waha::Conexoes::PorQuemGerencia.new(caixa).reconectar!(create(:user, account: account, role: :administrator))

      expect(motor.ligado?(app_id)).to be(true)
      motor.chamadas.clear
      expect { passo!(id) }.not_to have_enqueued_job(Waha::Conexoes::AcompanharReconexaoJob)
      expect(motor.chamadas).not_to include(:update_app, :logout_session)
      expect(tela).to include(status: 'connecting', qr: nil, other_person: be_a(String))
    end
  end

  describe 'recusas' do
    it 'caixa conectada não é desfeita' do
      expect { pedir! }.to raise_error(described_class::Recusa, 'already_connected')
      expect(motor.chamadas).not_to include(:logout_session, :restart_session)
    end

    it 'motor sem resposta: recusa, e a tela diz que não deu para ver' do
      motor.fora = true

      expect { pedir! }.to raise_error(described_class::Recusa, 'engine_unavailable')
      expect(tela).to include(status: 'unknown', connected: false, qr: nil)
      expect(pedido.atual).to be_nil
    end

    it 'o motor falhou no meio do pedido: a próxima tentativa recomeça' do
      motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
      motor.app_nao_grava = true
      expect { pedir! }.to raise_error(described_class::Recusa, 'reconnect_failed')

      motor.app_nao_grava = false
      pedir!
      expect(tela[:status]).to eq('awaiting_scan')
    end
  end

  it 'o acompanhamento se repete enquanto houver o que esperar, e para com a caixa apagada' do
    mostrar_qr!
    expect { passo! }.to have_enqueued_job(Waha::Conexoes::AcompanharReconexaoJob).with(caixa.id, pedido.atual['id'])

    motor.fora = true
    expect { passo! }.to have_enqueued_job(Waha::Conexoes::AcompanharReconexaoJob)
    expect { Waha::Conexoes::AcompanharReconexaoJob.perform_now(0, 'x') }.not_to have_enqueued_job
  end
end
