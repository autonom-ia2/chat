require 'rails_helper'

# #4010: o "Começar a vender" que o servidor ficou de tentar.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::Pedido do
  let(:account) { create(:account) }
  let(:pedido) { described_class.new(account, { 'kind' => 'post', 'perfil' => 'instagram-1', 'post_id' => '99' }) }

  after { Redis::Alfred.delete(described_class.chave(account.id)) }

  it 'o pedido novo tira a vez do anterior, que não mexe mais em nada', :aggregate_failures do
    primeiro = pedido.abrir!(texto: 'Curso')
    segundo = pedido.abrir!(texto: 'Livro')
    expect([primeiro, segundo].map { |id| pedido.vale?(id) }).to eq([false, true])

    pedido.nao_deu!(primeiro, 'not_on')
    expect(pedido.encerrar!(primeiro)).to be(false)
    expect(pedido.atual).to include('status' => 'trying', 'sells_text' => 'Livro')

    expect(pedido.encerrar!(segundo)).to be(true)
    expect(pedido.atual).to be_nil
  end

  it 'deixado para depois, fica só o texto: a tentativa que ainda corria não mexe nele, e a faixa não o mostra', :aggregate_failures do
    expect(pedido.deixar_para_depois!).to be(false)
    id = pedido.abrir!(texto: 'Curso')
    expect(pedido.deixar_para_depois!).to be(true)

    pedido.nao_deu!(id, 'try_again')
    expect(pedido.encerrar!(id)).to be(false)
    expect(pedido.vale?(id)).to be(false)
    expect(pedido.atual).to include('status' => 'later', 'sells_text' => 'Curso')
    expect(described_class.que_nao_deram(account)).to eq([])

    pedido.encerrar!
    expect(pedido.atual).to be_nil
  end

  it 'tocou de novo: guarda o texto novo até a venda começar, e o pedido aberto depois não é apagado', :aggregate_failures do
    pedido.nao_deu!(pedido.abrir!(texto: 'Curso'), 'try_again')
    pedido.deixar_para_depois!(texto: 'Livro')
    expect(pedido.atual).to include('status' => 'later', 'sells_text' => 'Livro')

    id = pedido.abrir!(texto: 'Aula')
    expect(pedido.encerrar!).to be(false)
    expect(pedido.vale?(id)).to be(true)
  end

  it 'não fica tentando para sempre: passou do limite, não deu', :aggregate_failures do
    id = pedido.abrir!(texto: 'Curso')

    travel_to(described_class::LIMITE.from_now + 1.minute) do
      expect(pedido.vale?(id)).to be(false)
      expect(pedido.atual).to include('status' => 'failed', 'error' => 'try_again')
      expect(described_class.que_nao_deram(account).sole).to include('kind' => 'post', 'target_id' => '99')
    end
  end

  it 'o que não deu há mais tempo que a guarda sai da lista, mesmo com a conta fazendo outros pedidos' do
    novo = described_class.new(account, { 'kind' => 'ad', 'ad_id' => '7' })
    travel_to((described_class::GUARDA + 1.minute).ago) { pedido.nao_deu!(pedido.abrir!(texto: 'Curso'), 'not_on') }
    novo.nao_deu!(novo.abrir!(texto: 'Livro'), 'not_on')

    expect(described_class.que_nao_deram(account).pluck('target_id')).to eq(['7'])
  end

  it 'o que alguém já viu na tela sai de Seus posts e continua na tela; o que está tentando não é marcado', :aggregate_failures do
    id = pedido.abrir!(texto: 'Curso')
    pedido.visto!
    pedido.nao_deu!(id, 'try_again')
    expect(described_class.que_nao_deram(account).size).to eq(1)

    pedido.visto!
    expect(described_class.que_nao_deram(account)).to eq([])
    expect(pedido.atual).to include('status' => 'failed', 'sells_text' => 'Curso')

    pedido.nao_deu!(pedido.abrir!(texto: 'Curso'), 'try_again')
    expect(described_class.que_nao_deram(account).size).to eq(1)
  end

  it 'cada conta lê só os seus' do
    pedido.nao_deu!(pedido.abrir!(texto: 'Curso'), 'not_on')
    expect(described_class.que_nao_deram(create(:account))).to eq([])
  end
end
