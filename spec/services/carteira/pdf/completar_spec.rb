require 'rails_helper'

# #4030 — o PDF lido depois diz de quem é o seguro, só quando ainda não se sabe. Os números são fictícios.
RSpec.describe Carteira::Pdf::Completar, :aggregate_failures do
  let(:seguro) { create(:carteira_apolice, bem: nil, numero: 'EX-000111', numero_chave: 'EX000111') }
  let(:deste_seguro) { { 'numero' => seguro.numero } }

  def completar(lidos)
    described_class.new(seguro, campos: %w[bem]).call(lidos)
  end

  it 'guarda o documento do segurado sem dizer que um campo da tela mudou' do
    expect(completar(deste_seguro.merge('segurado_documento' => '100.200.300-88'))).to eq([])
    expect(seguro.reload.dono_documento).to eq('10020030088')
  end

  it 'não troca o dono que já está guardado' do
    seguro.update!(dono_documento: '10020030088')

    lidos = deste_seguro.merge('segurado_documento' => '40050060007', 'bem' => 'Carro Exemplo')
    expect(completar(lidos).pluck(:campo)).to eq(['bem'])
    expect(seguro.reload).to have_attributes(dono_documento: '10020030088', bem: 'Carro Exemplo')
  end

  it 'o dono lido no PDF fica anotado nele, para sair junto com o Desfazer' do
    volta = { Carteira::Pdf::Desfazer::CHAVE => { 'dono' => nil } }
    anexado = seguro.eventos.create!(tipo: Carteira::Pdf::ANEXADO, quando: Time.current, valores: volta)
    completar(deste_seguro.merge('segurado_documento' => '10020030088'))

    lacrado = anexado.reload.valores.dig(Carteira::Pdf::Desfazer::CHAVE, Carteira::Pdf::Desfazer::DONO_DEPOIS)
    expect(lacrado).not_to include('10020030088')
    expect(Carteira::DonoDoSeguro.abrir(lacrado)).to eq('10020030088')
  end

  it 'o PDF de outra apólice, ou sem número, não diz de quem é este seguro' do
    completar('numero' => 'OUTRO-9', 'segurado_documento' => '10020030088')
    completar('segurado_documento' => '10020030088')

    expect(seguro.reload.dono_documento).to be_nil
  end
end
