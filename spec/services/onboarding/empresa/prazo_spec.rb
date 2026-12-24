require 'rails_helper'

RSpec.describe Onboarding::Empresa::Prazo do
  it 'corta a leitura lenta, mesmo com outra leitura por dentro que trata os próprios erros' do
    prazo = described_class.new(5)

    lido = prazo.ate(0.4) do
      3.times { prazo.ate(3) { sleep 2 } }
      'chegou ao fim'
    end

    expect(lido).to be_nil
    expect(prazo.gasto_ms).to be < 1_500
  end

  it 'a que falha não derruba as outras, e a ordem fica' do
    lidos = described_class.new(5).then do |prazo|
      prazo.juntos([1, 2, 3]) { |numero| prazo.com(1) { numero == 2 ? raise(IOError) : numero * 10 } }
    end

    expect(lidos).to eq([10, 30])
  end

  it 'a leitura que não obedece ao prazo não segura a resposta' do
    prazo = described_class.new(0.5)

    expect(prazo.juntos([1]) { prazo.com(1) { sleep 2 } }).to eq([])
    expect(prazo.gasto_ms).to be < 1_500
  end

  it 'sem tempo, nem começa' do
    expect { |leitura| described_class.new(0.1).ate(1, &leitura) }.not_to yield_control
  end
end
