require 'rails_helper'

describe Waha::Conexoes::Numero do
  def mesmo?(conectado, sessao)
    described_class.mesmo?({ 'id' => conectado }, sessao)
  end

  it 'compara o número do celular com o da caixa, com e sem o nono dígito' do
    expect(mesmo?('5511987650001@c.us', '5511987650001')).to be(true)
    expect(mesmo?('551187650001@c.us', '5511987650001')).to be(true)
    expect(mesmo?('5511987654321:12@c.us', '551187654321')).to be(true)
    expect(mesmo?('5511900000002@c.us', '5511900000001')).to be(false)
    expect(mesmo?('5521900000001@c.us', '5511900000001')).to be(false)
  end

  it 'número de outro país não tem nono dígito a tirar' do
    expect(mesmo?('3519100000012@c.us', '3519100000012')).to be(true)
    expect(mesmo?('351910000012@c.us', '3519100000012')).to be(false)
  end

  # #3407: a caixa pode ser de um fixo. O fixo 55 11 3555-1234 e o celular 55 11 9 3555-1234 são números diferentes.
  it 'o nono dígito não iguala um fixo a um celular' do
    expect(mesmo?('551135551234@c.us', '551135551234')).to be(true)
    expect(mesmo?('5511935551234@c.us', '551135551234')).to be(false)
    expect(mesmo?('5511987654321@c.us', '551135551234')).to be(false)
    expect(mesmo?('551135551234@c.us', '5511935551234')).to be(false)
  end

  it 'o celular do México e da Argentina vem do WhatsApp com um dígito a mais depois do código do país' do
    expect(mesmo?('5215512345678@c.us', '525512345678')).to be(true)
    expect(mesmo?('525512345678@c.us', '5215512345678')).to be(true)
    expect(mesmo?('5491123456789@c.us', '541123456789')).to be(true)
    expect(mesmo?('5491123456780@c.us', '541123456789')).to be(false)
    expect(mesmo?('14155552671@c.us', '14155552671')).to be(true)
    expect(mesmo?('14155552672@c.us', '14155552671')).to be(false)
  end

  it 'sem número de um dos lados, não há o que comparar' do
    expect(mesmo?(nil, '5511900000001')).to be_nil
    expect(described_class.mesmo?(nil, '5511900000001')).to be_nil
    expect(mesmo?('5511900000001@c.us', 'loja-centro')).to be_nil
    expect(mesmo?('5511900000001@c.us', nil)).to be_nil
  end
end
