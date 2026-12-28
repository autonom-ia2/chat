require 'rails_helper'

# #4260 — comparação exata depois de normalizar, sem adivinhar o sentido do nome.
describe Whatsapp::ComparaNomes do
  {
    %w[Maria Maria] => :igual,
    ['Maria Souza', 'maria  souza'] => :igual,
    %w[José JOSE] => :igual,
    ['Maria', 'Maria 🌸'] => :igual,
    %w[Jose José] => :mal_escrito,
    ['MARIA SOUZA', 'Maria Souza'] => :mal_escrito,
    ['Maria', 'Maria Souza'] => :pedaco,
    ['Souza', 'maria souza lima'] => :pedaco,
    ['Maria Souza', 'Maria'] => :mais_completo,
    %w[Ana Mariana] => :outro,
    ['Maria Souza', 'Maria Lima'] => :outro,
    %w[🌸 🌻] => :outro,
    %w[Maria 🌸] => :outro
  }.each do |(painel, outro), esperado|
    it "#{painel.inspect} e #{outro.inspect}: #{esperado}" do
      expect(described_class.relacao(painel, outro)).to eq(esperado)
    end
  end

  it 'reconhece número no nome' do
    expect([described_class.com_numero?('Cliente 1042'), described_class.com_numero?('Marina')]).to eq([true, false])
  end
end
