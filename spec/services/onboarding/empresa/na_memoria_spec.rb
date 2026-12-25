require 'rails_helper'

# #4087: o que a descoberta achou vira anotação do Guia, e trocar o CNPJ ou o site tira só o que veio dele.
RSpec.describe Onboarding::Empresa::NaMemoria do
  let(:conta) { create(:account) }
  let(:admin) { create(:user, account: conta, role: :administrator) }
  let(:memoria) { described_class.new(account: conta, autor: admin) }
  let(:pneus) do
    { 'nome' => 'Pneus Sul', 'atividade' => 'Comércio de pneus', 'cidade' => 'Curitiba', 'uf' => 'PR', 'cnpj' => '81403412000174',
      'site' => 'pneussul.com.br', 'descricao' => 'Pneus e alinhamento', 'trecho' => 'Texto da página' }
  end

  def anotado
    Autonomia::Guide::Memoria.fatos_da_empresa(conta).to_h { |fato| [fato.chave, [fato.texto, fato.fonte]] }
  end

  it 'anota cada fato com a fonte de onde veio' do
    memoria.anotar(pneus)

    expect(anotado).to eq('site' => ['pneussul.com.br', 'site'], 'cnpj' => ['81.403.412/0001-74', 'site'],
                          'o_que_vende' => ['Pneus e alinhamento', 'site'], 'nome_fantasia' => ['Pneus Sul', 'cnpj'],
                          'atividade' => ['Comércio de pneus', 'cnpj'], 'cidade' => ['Curitiba, PR', 'cnpj'])
  end

  it 'empresa nova não herda o que era da anterior, e o que a pessoa disse fica', :aggregate_failures do
    memoria.anotar(pneus)
    Autonomia::Guide::Memoria.fatos_da_empresa(conta).find_by(chave: 'cidade').corrigir('Pinhais, PR', autor: admin)

    memoria.anotar('nome' => 'Doce Lar', 'cidade' => 'Santos', 'uf' => 'SP', 'cnpj' => '45987005000198')

    expect(anotado).to eq('cnpj' => ['45.987.005/0001-98', 'cnpj'], 'nome_fantasia' => ['Doce Lar', 'cnpj'],
                          'cidade' => ['Pinhais, PR', 'pessoa'])
  end

  it 'a resposta nova entra mesmo quando ela já tinha corrigido o site da anterior' do
    memoria.anotar(pneus)
    Autonomia::Guide::Memoria.fatos_da_empresa(conta).find_by(chave: 'site').corrigir('outra.com.br', autor: admin)

    memoria.anotar('nome' => 'Doce Lar', 'site' => 'docelar.com.br')

    expect(anotado).to eq('site' => ['docelar.com.br', 'site'], 'nome_fantasia' => ['Doce Lar', 'site'])
  end

  it 'a correção da montagem não mexe no que ela escreveu à mão', :aggregate_failures do
    memoria.contou('Loja de pneus')
    memoria.contou('Oficina', no_lugar_de: 'Loja de pneus')
    expect(anotado['o_que_vende']).to eq(%w[Oficina pessoa])

    Autonomia::Guide::Memoria.fatos_da_empresa(conta).sole.corrigir('Oficina de motos', autor: admin)
    memoria.contou('Borracharia', no_lugar_de: 'Oficina')
    expect(anotado['o_que_vende']).to eq(['Oficina de motos', 'pessoa'])
  end

  it 'a anotação cortada por ser longa também acompanha a correção e sai com a empresa', :aggregate_failures do
    longo = "Loja [de pneus] #{'e serviços ' * 40}"
    memoria.contou(longo)
    memoria.contou('Oficina', no_lugar_de: longo)
    expect(anotado['o_que_vende']).to eq(%w[Oficina pessoa])

    memoria.contou(longo, no_lugar_de: 'Oficina')
    memoria.esquecer(longo)
    expect(anotado).to be_empty
  end

  it 'sem ramo antes, o que ela escreveu à mão fica' do
    memoria.contou('Oficina de motos')
    memoria.contou('Oficina', no_lugar_de: '')
    memoria.contou('Borracharia')

    expect(anotado['o_que_vende']).to eq(['Oficina de motos', 'pessoa'])
  end

  it 'com só o site, o nome vem dele' do
    memoria.anotar(pneus.slice('nome', 'site'))

    expect(anotado).to eq('site' => ['pneussul.com.br', 'site'], 'nome_fantasia' => ['Pneus Sul', 'site'])
  end
end
