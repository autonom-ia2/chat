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
                             preco_total_em_reais: 1250.5, coberturas: described_class::SEM_COBERTURAS }])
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
    seguro('NOVA', inicio_vigencia: hoje + 5, fim_vigencia: hoje + 370, apolice_anterior: antiga)
    expect(seguros.pluck(:numero_da_apolice, :situacao))
      .to eq([['ANTIGA', 'valendo hoje, e já renovado'], ['NOVA', 'ainda não começou a valer']])

    antiga.update!(fim_vigencia: hoje - 1)
    expect(seguros.pluck(:numero_da_apolice)).to eq(['NOVA'])
  end

  it 'a renovada que terminou fica enquanto a nova não tem dono' do
    seguro('ANTIGA', fim_vigencia: hoje - 5, renovado_em: Time.current)

    expect(seguros.pluck(:situacao)).to eq(['terminou e já foi renovado; a apólice nova está com a equipe'])
  end

  describe 'as coberturas' do
    let(:lidas) do
      [{ 'nome' => 'Vidros', 'contratada' => true, 'limite' => '2 usos', 'franquia' => 'R$ 350,00' },
       { 'nome' => 'Carro reserva', 'contratada' => false }, { 'nome' => 'Colisão', 'contratada' => true, 'conferir' => true }]
    end

    def com_coberturas(apolice, linhas = lidas)
      guardar_pdf_na(apolice)
      apolice.update!(coberturas: linhas, coberturas_do_pdf: apolice.pdf.blob_id)
    end

    def do_agente(**opcoes)
      described_class.new(account, cpf, **opcoes).call[:seguros].pluck(:numero_da_apolice, :coberturas).to_h
    end

    it 'vão no único seguro que vale, numa linha cada, e o vencido fica sem' do
      com_coberturas(seguro('VALE'))
      com_coberturas(seguro('VENCEU', fim_vigencia: hoje - 1))

      expect(do_agente).to eq('VENCEU' => nil,
                              'VALE' => ['Vidros | limite: 2 usos | franquia: R$ 350,00', 'Carro reserva | NÃO contratada',
                                         'Colisão | valor a conferir com a equipe'])
    end

    it 'com mais de um valendo, só as do número pedido, escrito como for' do
      com_coberturas(seguro('EX-1'))
      com_coberturas(seguro('EX-2'))

      expect(do_agente.values).to eq([described_class::PARA_VER] * 2)
      expect(do_agente(apolice: 'ex 2')).to include('EX-1' => described_class::PARA_VER, 'EX-2' => include('Carro reserva | NÃO contratada'))
    end

    it 'as do PDF que foi trocado não valem, e a lista longa avisa que há mais' do
      apolice = com_coberturas(seguro('VALE')) && Carteira::Apolice.find_by!(numero: 'VALE')
      apolice.update!(coberturas_do_pdf: 0)
      expect(do_agente['VALE']).to eq(described_class::SEM_COBERTURAS)

      longa = Array.new(60) { |n| { 'nome' => "#{n} #{'x' * 150}", 'contratada' => true } }
      apolice.update!(coberturas_do_pdf: apolice.pdf.blob_id, coberturas: longa)
      expect(do_agente['VALE'].last).to eq(described_class::HA_MAIS_COBERTURAS)
      expect(do_agente['VALE'].join.length).to be < 6_200
    end
  end

  it 'avisa quando há mais seguros do que mostra' do
    11.times { |n| seguro("EX-#{n}") }

    expect(described_class.new(account, cpf).call).to include(ha_mais: true, seguros: have_attributes(size: 10))
  end
end
