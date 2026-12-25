require 'rails_helper'

# #4222 — com que seguro o PDF pode conferir quando a IA diz que não é uma apólice. O leitor é um dublê: nada aqui chama a IA.
RSpec.describe Carteira::LerItem do
  let(:account) { conta_com_carteira }
  let(:pessoa) { create(:contact, account: account) }
  let(:leitor) { instance_double(Carteira::Leitor, ler: Carteira::Leitor::Resultado.recusado('nao_e_apolice')) }

  before do
    allow(Carteira::Leitor).to receive(:new).and_return(leitor)
    allow(Carteira::Leitor::DoCadastro).to receive_messages(do_seguro: :do_seguro, da_conta: :da_conta)
  end

  def ler(totais: {}, **do_item)
    leitura = create(:carteira_leitura, account: account, estado: 'lendo', totais: totais)
    item = create(:carteira_leitura_item, leitura: leitura, estado: 'lendo', **do_item)
    item.pdf.attach(io: StringIO.new('%PDF-1.4 exemplo'), filename: 'exemplo.pdf', content_type: 'application/pdf', identify: false)
    described_class.new(item).call
  end

  it 'o do seguro em que ele é anexado; em Trazer por PDFs, os da conta; o de outra corretora, nenhum' do
    ler(apolice: criar_apolice(pessoa), contact: pessoa)
    expect(leitor).to have_received(:ler).with(anything, a_hash_including(cadastro: :do_seguro)).once

    ler(totais: { Carteira::Leitura::DO_TRAZER => 1 })
    expect(leitor).to have_received(:ler).with(anything, a_hash_including(cadastro: :da_conta)).once

    ler(totais: { 'de_fora' => 1 }, contact: pessoa)
    expect(leitor).to have_received(:ler).with(anything, a_hash_including(cadastro: nil)).once
  end
end
