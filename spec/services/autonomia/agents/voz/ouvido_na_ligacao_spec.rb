require 'rails_helper'

# #4147 — o CPF falado na ligação: só o que não veio do que a agente leu. Os dados são fictícios.
RSpec.describe Autonomia::Agents::Voz::OuvidoNaLigacao, :aggregate_failures do
  let(:cpf) { '10020030088' }
  let(:call) { create(:call, status: 'in_progress') }
  let(:ouvido) { described_class.new(call) }

  def falas(*falas)
    call.update!(meta: { Waha::Ligacoes::Ia::Ligacao::FALAS => falas.map { |lado, texto| { 'lado' => lado, 'texto' => texto } } })
  end

  it 'vale o número que não está em nada do que ela leu' do
    ouvido.leu('Atenda bem. Cliente: oi, tudo bem?')

    expect(ouvido.falou?(cpf)).to be(true)
  end

  it 'não vale o que está na instrução nem o que uma ferramenta devolveu' do
    ouvido.leu('Pedido de antes: CPF 100.200.300-88')
    expect(ouvido.leu('{"documento":"40050060007"}')).to eq('{"documento":"40050060007"}')

    expect(ouvido.falou?(cpf)).to be(false)
    expect(ouvido.falou?('40050060007')).to be(false)
    expect(ouvido.falou?('11144477735')).to be(true)
  end

  it 'o que ela leu também vale quando o cliente falou os números, e não quando foi ela' do
    ouvido.leu('Pedido de antes: CPF 100.200.300-88')
    falas(['agente', 'É 100.200.300-88?'])
    expect(ouvido.falou?(cpf)).to be(false)

    falas(['cliente', 'É 100, 200'], ['agente', 'Pode falar.'], ['cliente', '300, final 88.'])
    expect(ouvido.falou?(cpf)).to be(true)
  end

  it 'sem saber o que ela leu, nada vale' do
    expect(ouvido.falou?(cpf)).to be(false)
  end
end
