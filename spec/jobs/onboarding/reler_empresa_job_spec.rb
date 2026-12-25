require 'rails_helper'

# #4087: a pessoa corrigiu o CNPJ ou o site, e o Guia lê a empresa certa sozinho. A descoberta é dublada.
RSpec.describe Onboarding::RelerEmpresaJob do
  let(:conta) { create(:account) }
  let(:admin) { create(:user, account: conta, role: :administrator) }
  let(:memorias) { Autonomia::Guide::Memoria.fatos_da_empresa(conta) }
  let(:doce) { Onboarding::Empresa::Achada.new(nome: 'Doce Lar', atividade: 'Confeitaria', cidade: 'Santos', uf: 'SP', cnpj: '45987005000198') }

  before do
    Onboarding::Empresa::NaMemoria.new(account: conta, autor: admin)
                                  .anotar('nome' => 'Pneus Sul', 'cidade' => 'Curitiba', 'uf' => 'PR', 'cnpj' => '81403412000174')
  end

  def descoberta(situacao, *achadas, &durante)
    resultado = Onboarding::Empresa::Descoberta::Resultado.new(situacao: situacao, achadas: achadas, fontes: [], tempo_ms: 1)
    busca = instance_double(Onboarding::Empresa::Descoberta)
    allow(busca).to receive(:perform) do
      durante&.call
      resultado
    end
    allow(Onboarding::Empresa::Descoberta).to receive(:new).and_return(busca)
  end

  def corrigir(chave, texto)
    perform_enqueued_jobs(only: described_class) { memorias.find_by(chave: chave).corrigir(texto, autor: admin) }
  end

  it 'corrigiu o CNPJ: preenche com a empresa certa, sem olhar o nome da conta nem o e-mail', :aggregate_failures do
    descoberta(:clara, doce)
    corrigir('cnpj', '45.987.005/0001-98')

    expect(Onboarding::Empresa::Descoberta).to have_received(:new).once.with(nome: nil, email: nil, resposta: { cnpj: '45.987.005/0001-98' })
    expect(memorias.pluck(:chave, :texto, :fonte))
      .to contain_exactly(['cnpj', '45.987.005/0001-98', 'pessoa'], ['nome_fantasia', 'Doce Lar', 'cnpj'],
                          %w[atividade Confeitaria cnpj], ['cidade', 'Santos, SP', 'cnpj'])
  end

  it 'corrigiu o site: vale o endereço como ela escreveu' do
    Onboarding::Empresa::NaMemoria.new(account: conta, autor: admin).anotar('nome' => 'Pneus Sul', 'site' => 'pneussul.com.br')
    descoberta(:clara, Onboarding::Empresa::Achada.new(nome: 'Doce Lar', site: 'docelar.com.br', descricao: 'Bolos por encomenda'))
    corrigir('site', 'www.docelar.com.br/contato')

    expect(memorias.pluck(:chave, :texto)).to contain_exactly(['site', 'www.docelar.com.br/contato'], ['nome_fantasia', 'Doce Lar'],
                                                              ['o_que_vende', 'Bolos por encomenda'])
  end

  it 'não achou: fica como a pessoa deixou' do
    descoberta(:nada)
    corrigir('cnpj', '45.987.005/0001-98')

    expect(memorias.pluck(:chave)).to eq(['cnpj'])
  end

  it 'a consulta estava fora do ar: tenta de novo sozinho e preenche', :aggregate_failures do
    descoberta(:nada)
    cnpj = memorias.find_by(chave: 'cnpj')
    cnpj.corrigir('45.987.005/0001-98', autor: admin)
    freeze_time do
      expect { described_class.perform_now(cnpj) }.to have_enqueued_job(described_class).at(1.minute.from_now)
    end
    expect(memorias.pluck(:chave)).to eq(['cnpj'])

    descoberta(:clara, doce)
    perform_enqueued_jobs(only: described_class)
    expect(memorias.find_by(chave: 'cidade').texto).to eq('Santos, SP')
  end

  it 'trocou de novo antes da nova tentativa: a antiga não traz de volta o que ela apagou', :aggregate_failures do
    descoberta(:clara, doce)
    corrigir('cnpj', '45.987.005/0001-98')
    memorias.find_by(chave: 'cidade').destroy!
    described_class.perform_now(memorias.find_by(chave: 'cnpj'), '11.222.333/0001-81')

    expect(Onboarding::Empresa::Descoberta).to have_received(:new).once
    expect(memorias.pluck(:chave)).to contain_exactly('cnpj', 'nome_fantasia', 'atividade')
  end

  it 'apagou o CNPJ enquanto o Guia lia: nada volta' do
    descoberta(:clara, doce) { memorias.find_by(chave: 'cnpj').destroy! }
    corrigir('cnpj', '45.987.005/0001-98')

    expect(memorias).to be_empty
  end

  it 'recusou a empresa enquanto o Guia lia: nada volta' do
    descoberta(:clara, doce) { Onboarding::Montagem::NaFila.recusar(conta, admin) }
    corrigir('cnpj', '45.987.005/0001-98')

    expect(memorias).to be_empty
  end

  it 'corrigir outro fato, ou só a pontuação do CNPJ, não relê' do
    expect do
      memorias.find_by(chave: 'cidade').corrigir('Pinhais, PR', autor: admin)
      memorias.find_by(chave: 'cnpj').corrigir('81403412000174', autor: admin)
    end.not_to have_enqueued_job(described_class)
  end
end
