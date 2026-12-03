require 'rails_helper'

describe Waha::Conexoes::Numero do
  def mesmo?(conectado, sessao)
    described_class.mesmo?({ 'id' => conectado }, sessao)
  end

  it 'compara o número do celular com o da caixa, com e sem o nono dígito' do
    expect(mesmo?('5511900000001@c.us', '5511900000001')).to be(true)
    expect(mesmo?('551100000001@c.us', '5511900000001')).to be(true)
    expect(mesmo?('5511900000001:12@c.us', '551100000001')).to be(true)
    expect(mesmo?('5511900000002@c.us', '5511900000001')).to be(false)
    expect(mesmo?('5521900000001@c.us', '5511900000001')).to be(false)
  end

  it 'número de outro país não tem nono dígito a tirar' do
    expect(mesmo?('3519100000012@c.us', '3519100000012')).to be(true)
    expect(mesmo?('351910000012@c.us', '3519100000012')).to be(false)
  end

  it 'sem número de um dos lados, não há o que comparar' do
    expect(mesmo?(nil, '5511900000001')).to be_nil
    expect(described_class.mesmo?(nil, '5511900000001')).to be_nil
    expect(mesmo?('5511900000001@c.us', 'loja-centro')).to be_nil
    expect(mesmo?('5511900000001@c.us', nil)).to be_nil
  end
end
