require 'rails_helper'

# #4030 — de quem é o seguro fica guardado nele, e não na ficha. Os números são fictícios.
RSpec.describe Carteira::DonoDoSeguro, :aggregate_failures do
  let(:seguro) { create(:carteira_apolice, dono_documento: '10020030088') }

  it 'canonico devolve a forma de comparação, ou nil quando o número falta ou não confere' do
    expect(described_class.canonico('100.200.300-88')).to eq('10020030088')
    expect([nil, '', '100.200.300-00', 'sem número'].map { |texto| described_class.canonico(texto) }).to all(be_nil)
  end

  it 'recusa o número que não confere ou fora da forma de comparação, sem repeti-lo na mensagem' do
    %w[10020030000 100.200.300-88].each do |numero|
      seguro.dono_documento = numero

      expect(seguro).not_to be_valid
      expect(seguro.errors.full_messages.join).not_to include(numero)
    end
  end

  it 'não aparece no inspect nem no JSON padrão do model, junto com os dados do segurado' do
    seguro.update!(placa: 'EXM0A00')

    expect(seguro.inspect).not_to include('10020030088')
    expect(seguro.as_json.keys).not_to include('dono_documento', 'placa')
    expect(seguro.to_json).not_to include('10020030088')
  end

  it 'é cifrado quando a instalação tem as chaves' do
    expect(Carteira::Apolice.encrypted_attributes.to_a.include?(:dono_documento)).to eq(Chatwoot.encryption_configured?)
  end

  it 'não muda quando duas fichas são juntadas, mesmo que o documento da ficha que sai seja apagado' do
    account = seguro.account
    fica = create(:contact, account: account)
    documentos = Relacionamentos::Documentos.new(account)
    documentos.guardar(seguro.contact, '10020030088')
    documentos.guardar(fica, '40050060007')

    ContactMergeAction.new(account: account, base_contact: fica, mergee_contact: seguro.contact).perform

    expect(seguro.reload).to have_attributes(contact_id: fica.id, dono_documento: '10020030088')
    expect(documentos.ler(fica).valor).to eq('40050060007')
  end
end
