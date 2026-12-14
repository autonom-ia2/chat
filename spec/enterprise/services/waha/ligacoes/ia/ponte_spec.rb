require 'rails_helper'

# #3530 — o endereço da OpenAI é da conta: recusado pela trava, a ponte não abre conexão nenhuma, e a chave não sai.
describe Waha::Ligacoes::Ia::Ponte do
  let(:ponte) { described_class.new('call_id' => 1, 'agent_id' => 2) }

  before { allow(Waha::Ligacoes::Ia::Conexao).to receive(:abrir) }

  def abrir_com(api_base, motor_de_voz: Waha::Ligacoes::Ia::MotorDeVoz::Realtime)
    ligacao = instance_double(Waha::Ligacoes::Ia::Ligacao, chave: { api_key: 'chave-de-teste', api_base: api_base },
                                                           motor_de_voz: motor_de_voz)
    ponte.instance_variable_set(:@ligacao, ligacao)
    ponte.send(:abrir_sessao)
  end

  it 'endereço interno: recusa antes de conectar e a chave não é enviada a lugar nenhum' do
    expect { abrir_com('https://169.254.169.254') }.to raise_error(Crm::Ai::ApiBaseGuard::BlockedError)
    expect(Waha::Ligacoes::Ia::Conexao).not_to have_received(:abrir)
  end

  it 'endereço sem TLS: recusa antes de conectar' do
    expect { abrir_com('http://api.openai.com') }.to raise_error(Crm::Ai::ApiBaseGuard::BlockedError)
    expect(Waha::Ligacoes::Ia::Conexao).not_to have_received(:abrir)
  end

  # #3659 — o motor de voz é o da ligação: com o GPT-Live, a mesma trava vale antes de conectar.
  it 'no GPT-Live, o endereço interno também é recusado antes de conectar' do
    expect { abrir_com('https://169.254.169.254', motor_de_voz: Waha::Ligacoes::Ia::MotorDeVoz::Live) }
      .to raise_error(Crm::Ai::ApiBaseGuard::BlockedError)
    expect(Waha::Ligacoes::Ia::Conexao).not_to have_received(:abrir)
  end

  it 'abre a sessão no motor de voz da ligação' do
    allow(Crm::Ai::ApiBaseGuard).to receive(:validate!).and_return('https://api.openai.com')
    ligacao = instance_double(Waha::Ligacoes::Ia::Ligacao, chave: { api_key: 'chave-de-teste' },
                                                           motor_de_voz: Waha::Ligacoes::Ia::MotorDeVoz::Live)
    ponte.instance_variable_set(:@ligacao, ligacao)

    expect(ponte.send(:abrir_voz, ligacao.chave)).to be_a(Waha::Ligacoes::Ia::MotorDeVoz::Live)
    expect(Waha::Ligacoes::Ia::Conexao).to have_received(:abrir)
      .with('wss://api.openai.com/v1/live/sessions', cabecalhos: [['authorization', 'Bearer chave-de-teste']])
  end

  # #3673 — o GPT-Live que não dá, por um motivo que não é da conta, não deixa o cliente sem atendimento: a mesma
  # ligação sai pela Realtime. Crédito e chave inválida seguem para a equipe (a Realtime falharia igual).
  describe 'a queda do GPT-Live para a Realtime' do
    let(:pela_realtime) { { fala: 'Oi!', audio: 'saudação da Realtime' } }
    let(:realtime) { motor_falso(pela_realtime) }
    let(:quedas) { [] }
    let(:http) { Struct.new(:status) }

    def motor_falso(saudacao)
      Class.new do
        define_singleton_method(:endereco) { |_chave| 'wss://api.openai.com/x' }
        define_singleton_method(:cabecalhos) { |_chave| [] }
        define_method(:initialize) { |_conexao| nil }
        define_method(:configurar) { |**| nil }
        define_method(:saudar) { |_texto| saudacao.respond_to?(:call) ? saudacao.call : saudacao }
        define_method(:fechar) { [] }
      end
    end

    def ligacao_com(live)
      ligacao = instance_double(Waha::Ligacoes::Ia::Ligacao, chave: { api_key: 'chave-de-teste' }, sessao: {}, saudacao: 'Oi!',
                                                             saudacao_deu_certo: nil, nao_pode_atender: nil)
      no_live = true
      allow(ligacao).to receive(:live?) { no_live }
      allow(ligacao).to receive(:motor_de_voz) { no_live ? live : realtime }
      allow(ligacao).to receive(:cair_para_a_realtime) do |motivo|
        quedas << motivo
        no_live = false
      end
      ponte.instance_variable_set(:@ligacao, ligacao)
      ligacao
    end

    def saudacao
      Sync { ponte.send(:saudar) || ponte.send(:saudar_pela_realtime) }
    end

    it 'o api_base da conta sem o Live (404 na abertura): atende pela Realtime' do
      live = motor_falso(pela_realtime)
      allow(Waha::Ligacoes::Ia::Conexao).to receive(:abrir) do |url, **|
        raise Async::WebSocket::ConnectionError.new("sem o Live em #{url}", http.new(404)) if quedas.empty?
      end
      ligacao_com(live)

      expect(saudacao).to eq('saudação da Realtime')
      expect(quedas).to eq(['nao_abriu_404'])
    end

    # #3642 — o contratado com voz.md atende só no Live (Ligacao#cair_para_a_realtime não troca o motor): a Realtime não
    # abre e a ligação segue tocando para a equipe. O agente comum cai para a Realtime (os exemplos ao lado).
    it 'o agente que atende só no Live: o Live falha, a Realtime não abre e a ligação segue para a equipe', :aggregate_failures do
      allow(Waha::Ligacoes::Ia::Conexao).to receive(:abrir) { raise EOFError }
      ligacao = ligacao_com(motor_falso(pela_realtime))
      allow(ligacao).to receive(:cair_para_a_realtime) { |motivo| quedas << motivo }

      expect(saudacao).to be_nil
      expect(quedas).to eq(['nao_abriu_conexao'])
      expect(Waha::Ligacoes::Ia::Conexao).to have_received(:abrir).once
    end

    it 'a conexão com o Live cai na abertura (EOF no handshake): atende pela Realtime' do
      allow(Waha::Ligacoes::Ia::Conexao).to receive(:abrir) { raise EOFError if quedas.empty? }
      ligacao_com(motor_falso(pela_realtime))

      expect(saudacao).to eq('saudação da Realtime')
      expect(quedas).to eq(['nao_abriu_conexao'])
    end

    it 'o Live recusa a sessão por um motivo que não é da conta (modelo sem acesso): atende pela Realtime' do
      ligacao_com(motor_falso({ recusa: { codigo: 'model_not_found', motivo: nil } }))

      expect(saudacao).to eq('saudação da Realtime')
      expect(quedas).to eq(['model_not_found'])
    end

    it 'o clipe da saudação não ficou pronto: atende pela Realtime' do
      ligacao_com(motor_falso({ fala: 'Oi!' }))

      expect(saudacao).to eq('saudação da Realtime')
      expect(quedas).to eq(['sem_clipe'])
    end

    it 'a saudação do Live não chegou a tempo (o clipe ainda gravando): atende pela Realtime' do
      ligacao_com(motor_falso(-> { raise Async::TimeoutError }))

      expect(saudacao).to eq('saudação da Realtime')
      expect(quedas).to eq(['saudacao_demorou'])
    end

    it 'sem crédito na conta: não cai para a Realtime, a ligação segue para a equipe' do
      ligacao = ligacao_com(motor_falso({ recusa: { codigo: 'insufficient_quota', motivo: 'sem_credito' } }))

      expect(saudacao).to be_nil
      expect(quedas).to be_empty
      expect(ligacao).to have_received(:nao_pode_atender).with('sem_credito')
    end

    it 'chave inválida (401 na abertura): não cai para a Realtime' do
      allow(Waha::Ligacoes::Ia::Conexao).to receive(:abrir).and_raise(Async::WebSocket::ConnectionError.new('chave', http.new(401)))
      ligacao = ligacao_com(motor_falso(pela_realtime))

      expect { saudacao }.to raise_error(Async::WebSocket::ConnectionError)
      expect(quedas).to be_empty
      expect(ligacao).to have_received(:nao_pode_atender).with(Autonomia::Agents::Voz::Parada::CHAVE_INVALIDA)
    end

    context 'without a saudação da Realtime também' do
      let(:pela_realtime) { { fala: 'Oi!' } }

      it 'não tenta de novo: a ligação segue para a equipe' do
        ligacao_com(motor_falso({ fala: 'Oi!' }))

        expect(saudacao).to be_nil
        expect(quedas).to eq(['sem_clipe'])
      end
    end
  end
end
