require 'rails_helper'

# #3273 — o registro único do que muda de um fornecedor para outro no acesso do corretor. A Universal segue com login e
# senha nas mesmas colunas cifradas e a mesma conferência pelo Setup.
RSpec.describe Autonomia::Seguradoras::Fornecedores do
  it 'campos da Universal: login e senha, nas colunas login e senha, só a senha como segredo' do
    expect(described_class.campos('universal')).to eq([{ nome: 'login', coluna: :login },
                                                       { nome: 'senha', coluna: :senha, segredo: true }])
  end

  it 'o modelo da Bia é da Universal' do
    expect(described_class.do_modelo('seguro_viagem_universal')).to eq('universal')
  end

  it 'a conferência da Universal é a do Setup' do
    expect(described_class.conferencia('universal')).to eq(Autonomia::Seguradoras::Universal::Conferencia)
  end

  it 'os códigos da Universal são os do cliente dela' do
    expect(described_class.codigos('universal')).to eq(Autonomia::Seguradoras::Universal::Codigos::TODOS)
  end

  it 'só a Universal por enquanto' do
    expect(described_class.chaves).to eq(['universal'])
  end

  it 'fornecedor ou modelo desconhecido levanta, sem cair na Universal' do
    expect { described_class.campos('outro') }.to raise_error(KeyError)
    expect { described_class.do_modelo('modelo_que_nao_existe') }.to raise_error(KeyError)
  end
end
