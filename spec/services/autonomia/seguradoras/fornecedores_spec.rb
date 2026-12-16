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

  it 'a Universal, a Justos (#3273) e a Akad (#3967)' do
    expect(described_class.chaves).to eq(%w[universal justos akad])
  end

  it 'a Akad: login e senha nas colunas cifradas, só a senha como segredo, e sem comissão', :aggregate_failures do
    expect(described_class.campos('akad')).to eq([{ nome: 'login', coluna: :login }, { nome: 'senha', coluna: :senha, segredo: true }])
    expect(described_class.codigos('akad')).to eq(Autonomia::Seguradoras::Akad::Codigos::TODOS)
    expect(described_class.conferencia('akad')).to eq(Autonomia::Seguradoras::Akad::Conferencia)
    expect(described_class.comissao('akad')).to be_nil
  end

  # #3273: o broker_id e o CNPJ da corretora nas mesmas colunas cifradas; nenhum dos dois é segredo digitado, e o CNPJ
  # vai só com os dígitos.
  it 'campos da Justos: broker_id em login e cnpj em senha, sem segredo, o CNPJ só com os dígitos' do
    expect(described_class.campos('justos')).to eq([{ nome: 'broker_id', coluna: :login },
                                                    { nome: 'cnpj', coluna: :senha, alfanumerico: true }])
  end

  it 'o modelo do Seguro Auto é da Justos, com os códigos e a conferência dela', :aggregate_failures do
    expect(described_class.do_modelo('seguro_auto_justos')).to eq('justos')
    expect(described_class.codigos('justos')).to eq(Autonomia::Seguradoras::Justos::Codigos::TODOS)
    expect(described_class::CATALOGO.fetch('justos')[:conferencia]).to eq('Autonomia::Seguradoras::Justos::Conferencia')
  end

  it 'Fornecedores.comissao: 10 a 25 com padrão 10 na Justos e nil na Universal', :aggregate_failures do
    expect(described_class.comissao('justos')).to eq(faixa: 10..25, padrao: 10)
    expect(described_class.comissao('universal')).to be_nil
    expect { described_class.comissao('outro') }.to raise_error(KeyError)
  end

  it 'fornecedor ou modelo desconhecido levanta, sem cair na Universal' do
    expect { described_class.campos('outro') }.to raise_error(KeyError)
    expect { described_class.do_modelo('modelo_que_nao_existe') }.to raise_error(KeyError)
  end
end
