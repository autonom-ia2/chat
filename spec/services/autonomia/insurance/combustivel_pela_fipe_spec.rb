require 'rails_helper'

RSpec.describe Autonomia::Insurance::CombustivelPelaFipe do
  let(:apoio) { instance_double(Autonomia::FerramentasProntas::Apoio) }

  def codigo(fipe_code: '0050001', ano: '2018', tipo: 'c')
    described_class.codigo(fipe_code: fipe_code, ano: ano, tipo: tipo, conta: 1)
  end

  def responde(*combustiveis)
    allow(Autonomia::FerramentasProntas::Apoio).to receive(:new).and_return(apoio)
    allow(apoio).to receive(:dados).and_return('precos' => combustiveis.map { |nome| { 'combustivel' => nome } })
  end

  it 'manda diesel ao portal como 3, pedindo a FIPE com o código no formato dela e o tipo do veículo' do
    responde('Diesel')

    expect(codigo).to eq(3)
    expect(apoio).to have_received(:dados)
      .with('preco', { 'tipo' => 'caminhoes', 'codigo_fipe' => '005000-1', 'ano' => 2018 })
  end

  it 'traduz álcool, elétrico e híbrido sem depender de acento ou maiúscula' do
    { 'Álcool' => 2, 'ELÉTRICO' => 5, 'Híbrido' => 11 }.each do |nome, esperado|
      responde(nome)
      expect(codigo(tipo: 'v')).to eq(esperado)
    end
  end

  it 'gasolina e flex não vão: o padrão do portal (flex) fica' do
    %w[Gasolina Flex].each do |nome|
      responde(nome)
      expect(codigo(tipo: 'v')).to be_nil
    end
  end

  it 'dois combustíveis no mesmo código e ano não decidem nada' do
    responde('Diesel', 'Gasolina')

    expect(codigo).to be_nil
  end

  it 'linha sem combustível deixa a resposta incerta: não vai nada' do
    responde('Diesel', nil)

    expect(codigo).to be_nil
  end

  it 'sem código de 7 dígitos, sem ano ou com tipo que não é carro, moto ou caminhão não consulta a FIPE' do
    responde('Diesel')

    expect(codigo(fipe_code: '123')).to be_nil
    expect(codigo(ano: nil)).to be_nil
    expect(codigo(tipo: 'x')).to be_nil
    expect(apoio).not_to have_received(:dados)
  end

  describe 'a FIPE de verdade (BrasilAPI pelo WebMock, na forma da resposta real)' do
    before { resolver_hosts_das_prontas }

    it 'lê o combustível da resposta crua e manda diesel como 3' do
      fonte_responde('https://brasilapi.com.br/api/fipe/preco/v1/509208-6',
                     [{ valor: 'R$ 98.000,00', marca: 'Mercedes-Benz', modelo: 'L-1620 2p (diesel)', anoModelo: 2004,
                        combustivel: 'Diesel', codigoFipe: '509208-6', mesReferencia: 'novembro de 2026',
                        tipoVeiculo: 3, siglaCombustivel: 'D' }])

      expect(codigo(fipe_code: '5092086', ano: '2004')).to eq(3)
    end

    it 'BrasilAPI e reserva fora do ar: nil, sem derrubar a cotação' do
      allow(Rails.logger).to receive(:warn)

      expect(codigo(fipe_code: '5092094', ano: '2004')).to be_nil
    end
  end

  it 'FIPE fora do ar não derruba a cotação: volta nil e registra' do
    allow(Autonomia::FerramentasProntas::Apoio).to receive(:new).and_return(apoio)
    allow(apoio).to receive(:dados).and_raise(Autonomia::FerramentasProntas::Apoio::SemResposta.new([]))
    allow(Rails.logger).to receive(:warn)

    expect(codigo).to be_nil
    expect(Rails.logger).to have_received(:warn).with(a_string_including('combustivel pela fipe indisponivel'))
  end
end
