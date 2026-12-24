require 'rails_helper'

RSpec.describe Onboarding::Empresa::BuscaPaga do
  def candidata(cnpj, razao, fantasia: nil, situacao: 'ATIVA')
    Autonomia::Prospecting::Research::BigDataCorpDiscovery::Candidate.new(cnpj: cnpj, name: razao, trade_name: fantasia, status: situacao)
  end

  it 'devolve só as ativas que têm o nome, na razão social ou no nome fantasia' do
    achadas = [candidata('1', 'PNEUS SUL LTDA', fantasia: 'PS AUTO CENTER'), candidata('2', 'C E R LTDA', fantasia: 'PNEUS SUL'),
               candidata('3', 'PNEUS SUL LTDA', situacao: 'BAIXADA'), candidata('4', 'PNEUS NORTE LTDA')]
    resultado = Autonomia::Prospecting::Research::BigDataCorpDiscovery::Result.new(candidates: achadas)
    busca = instance_double(Autonomia::Prospecting::Research::BigDataCorpDiscovery, discover: resultado)
    allow(Autonomia::Prospecting::Research::BigDataCorpDiscovery).to receive(:new).and_return(busca)

    expect(described_class.cnpjs('Pneus Sul')).to eq(%w[1 2])
  end

  it 'as duas chamadas cabem no teto' do
    expect(described_class::TEMPO_DO_TOKEN + described_class::TEMPO_DA_CONSULTA).to be < described_class::TEMPO
  end
end
