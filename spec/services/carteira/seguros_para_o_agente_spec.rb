require 'rails_helper'

# #4030 — o que o agente lê dos seguros do cliente confirmado. Os dados são fictícios.
RSpec.describe Carteira::SegurosParaOAgente, :aggregate_failures do
  let(:account) { conta_com_carteira }
  let(:pessoa) { create(:contact, account: account, name: 'Nome Da Ficha') }
  let(:cpf) { '10020030088' }
  let(:hoje) { Carteira::Selo.hoje(account) }

  def seguro(numero, **campos)
    criar_apolice(pessoa, numero: numero, seguradora: 'Seguradora Exemplo', dono_documento: cpf, **campos)
  end

  def seguros
    described_class.new(account, cpf).call[:seguros]
  end

  it 'traz os dados do seguro, sem o CPF, os dados pessoais nem o nome da ficha' do
    seguro('EX-1', bem: 'Carro Exemplo', valor_centavos: 125_050, inicio_vigencia: hoje - 10, fim_vigencia: hoje + 30,
                   segurado_nascimento: '1985-03-10', placa: 'ABC1D23', cep: '01001000')

    expect(seguros).to eq([{ tipo: 'auto', seguradora: 'Seguradora Exemplo', numero_da_apolice: 'EX-1', o_que_esta_segurado: 'Carro Exemplo',
                             comeca: (hoje - 10).iso8601, termina: (hoje + 30).iso8601, situacao: 'valendo hoje', dias_para_terminar: 30,
                             preco_total_em_reais: 1250.5 }])
  end

  it 'só os deste CPF, nesta conta, com o que vale primeiro e sem os muito antigos' do
    seguro('VENCIDO', fim_vigencia: hoje - 5)
    seguro('CANCELADO', fim_vigencia: hoje + 90, cancelado_em: Time.current)
    seguro('ANTIGO', fim_vigencia: hoje - 400)
    seguro('VALE', fim_vigencia: hoje + 60)
    seguro('DE-OUTRO', dono_documento: '40050060007')
    seguro('SEM-DONO', dono_documento: nil)
    create(:carteira_apolice, dono_documento: cpf)

    expect(seguros.pluck(:numero_da_apolice, :situacao)).to eq([['VALE', 'valendo hoje'], %w[VENCIDO venceu], %w[CANCELADO cancelado]])
  end

  it 'na renovação antecipada, a que vale hoje vem primeiro, e a nova diz que ainda não começou' do
    antiga = seguro('ANTIGA', fim_vigencia: hoje + 5, renovado_em: Time.current)
    nova = seguro('NOVA', inicio_vigencia: hoje + 5, fim_vigencia: hoje + 370, apolice_anterior: antiga)
    expect(seguros.pluck(:numero_da_apolice, :situacao))
      .to eq([['ANTIGA', 'valendo hoje, e já renovado'], ['NOVA', 'ainda não começou a valer']])

    nova.update!(inicio_vigencia: hoje)
    expect(seguros.pluck(:numero_da_apolice)).to eq(['NOVA'])
  end

  it 'a renovada que terminou fica enquanto a nova não tem dono' do
    seguro('ANTIGA', fim_vigencia: hoje - 5, renovado_em: Time.current)

    expect(seguros.pluck(:situacao)).to eq(['terminou e já foi renovado; a apólice nova está com a equipe'])
  end

  it 'avisa quando há mais seguros do que mostra' do
    11.times { |n| seguro("EX-#{n}") }

    expect(described_class.new(account, cpf).call).to include(ha_mais: true, seguros: have_attributes(size: 10))
  end
end
