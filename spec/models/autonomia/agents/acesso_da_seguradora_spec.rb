require 'rails_helper'

RSpec.describe Autonomia::Agents::AcessoDaSeguradora do
  let(:account) { create(:account) }
  let(:agente) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente', agent_type: 'custom') }

  before { enable_test_encryption! }

  it 'guarda login e senha cifrados' do
    acesso = described_class.create!(account: account, agent: agente, login: 'corretor.teste', senha: 's3nha-teste')
    cru = ActiveRecord::Base.connection.select_one("SELECT login, senha FROM autonomia_acessos_da_seguradora WHERE id = #{acesso.id}")
    expect(cru['login']).not_to include('corretor.teste')
    expect(cru['senha']).not_to include('s3nha-teste')
  end

  it 'dica do login: dois primeiros, três pontos, dois últimos' do
    expect(described_class.new(login: 'corretor.teste').tap(&:valid?).login_dica).to eq('co•••te')
    expect(described_class.new(login: 'abcd').tap(&:valid?).login_dica).to eq('•••')
  end

  it 'payload público nunca tem login nem senha' do
    acesso = described_class.create!(account: account, agent: agente, login: 'corretor.teste', senha: 's3nha-teste')
    payload = acesso.payload_publico
    expect(payload.keys).to contain_exactly(:seguradora, :login_dica, :estado, :motivo, :conferido_em)
    expect(payload.to_json).not_to include('s3nha-teste', 'corretor.teste')
  end

  it 'recusa gravar sem cofre configurado' do
    allow(Chatwoot).to receive(:encryption_configured?).and_return(false)
    expect { described_class.create!(account: account, agent: agente, login: 'x1', senha: 'y1') }
      .to raise_error(ActiveRecord::RecordInvalid)
  end

  it 'um por agente' do
    described_class.create!(account: account, agent: agente, login: 'a1b2c3', senha: 'x')
    expect { described_class.create!(account: account, agent: agente, login: 'd4e5f6', senha: 'y') }
      .to raise_error(ActiveRecord::RecordInvalid)
  end

  it 'motivo só com os códigos da Universal' do
    expect(described_class.new(account: account, agent: agente, motivo: 'qualquer')).not_to be_valid
    expect(described_class.new(account: account, agent: agente, motivo: 'pedido_invalido')).to be_valid
  end

  # #3273: os códigos de `motivo` são os do fornecedor do acesso (`Seguradoras::Fornecedores`), não sempre os da Universal.
  it 'motivo de outro fornecedor é inválido' do
    do_registro = { campos: [], codigos: %w[codigo_do_teste], conferencia: 'Object' }
    stub_const('Autonomia::Seguradoras::Fornecedores::CATALOGO',
               Autonomia::Seguradoras::Fornecedores::CATALOGO.merge('teste' => do_registro))

    do_teste = described_class.new(account: account, agent: agente, seguradora: 'teste', motivo: 'pedido_invalido')
    expect(do_teste).not_to be_valid
    expect(do_teste.errors.of_kind?(:motivo, :inclusion)).to be(true)
    expect(described_class.new(account: account, agent: agente, seguradora: 'teste', motivo: 'codigo_do_teste')).to be_valid
    expect(described_class.new(account: account, agent: agente, motivo: 'codigo_do_teste')).not_to be_valid
  end

  it 'fornecedor fora do registro é inválido' do
    acesso = described_class.new(account: account, agent: agente, seguradora: 'outra', motivo: 'pedido_invalido')
    expect(acesso).not_to be_valid
    expect(acesso.errors.of_kind?(:seguradora, :inclusion)).to be(true)
    expect(acesso.errors.of_kind?(:motivo, :inclusion)).to be(false)
  end

  # #3273: a comissão da corretora na Justos, na faixa do fornecedor (`Fornecedores.comissao`), nula = o padrão.
  describe 'comissão' do
    def acesso_da(seguradora, comissao)
      described_class.new(account: account, agent: agente, seguradora: seguradora, comissao_percentual: comissao)
    end

    it 'comissão fora de 10..25 é inválida na Justos' do
      [9, 26].each do |fora|
        acesso = acesso_da('justos', fora)
        expect(acesso).not_to be_valid
        expect(acesso.errors.of_kind?(:comissao_percentual, :inclusion)).to be(true)
      end
      expect(acesso_da('justos', 10)).to be_valid
      expect(acesso_da('justos', 25)).to be_valid
    end

    it 'comissão não inteira é inválida' do
      acesso = acesso_da('justos', '12.5')
      expect(acesso).not_to be_valid
      expect(acesso.errors.of_kind?(:comissao_percentual, :not_an_integer)).to be(true)
    end

    it 'nula vale o padrão 10; escolhida vale ela' do
      expect(acesso_da('justos', nil)).to be_valid
      expect(acesso_da('justos', nil).comissao_efetiva).to eq(10)
      expect(acesso_da('justos', 15).comissao_efetiva).to eq(15)
    end

    it 'Universal sem comissão continua válida, sem comissão efetiva' do
      universal = acesso_da('universal', nil)
      expect(universal).to be_valid
      expect(universal.comissao_efetiva).to be_nil
    end

    it 'Universal com comissão é inválida' do
      universal = acesso_da('universal', 15)
      expect(universal).not_to be_valid
      expect(universal.errors.of_kind?(:comissao_percentual, :present)).to be(true)
    end

    it 'grava e relê a comissão da Justos' do
      acesso = described_class.create!(account: account, agent: agente, seguradora: 'justos', login: 'corretora-1',
                                       senha: '12345678000199', comissao_percentual: 20)
      expect(described_class.find(acesso.id).comissao_efetiva).to eq(20)
    end

    # #3273 (T8): a comissão é financeiro: só o payload do administrador a traz, e só na linha gravada da Justos.
    it 'payload público traz a comissão só para o administrador, só na Justos gravada', :aggregate_failures do
      justos = described_class.create!(account: account, agent: agente, seguradora: 'justos', login: 'corretora-1',
                                       senha: '12345678000190', estado: 'ok')
      expect(justos.payload_publico).not_to have_key(:comissao_percentual)
      expect(justos.payload_publico(administrador: true)).to include(comissao_percentual: 10)
      expect(justos.payload_publico(administrador: true).to_json).not_to include('corretora-1', '12345678000190')
      expect(acesso_da('justos', 15).payload_publico(administrador: true)).not_to have_key(:comissao_percentual)
      outro = Autonomia::Agents::Agent.create!(account: account, name: 'Outro', agent_type: 'custom')
      universal = described_class.create!(account: account, agent: outro, login: 'corretor.teste', senha: 'x1')
      expect(universal.payload_publico(administrador: true).keys)
        .to contain_exactly(:seguradora, :login_dica, :estado, :motivo, :conferido_em)
    end
  end

  it 'tarifa de acordo pela nossa chave' do
    expect(described_class.new(capacidades: { 'tarifa_acordo' => true }).tarifa_acordo?).to be(true)
    expect(described_class.new(capacidades: {}).tarifa_acordo?).to be(false)
  end
end
