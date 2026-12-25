require 'rails_helper'

# #4082 — o motivo de cada conversa vem com o trecho que o prova, e o trecho está mesmo escrito nela.
RSpec.describe Autonomia::Guide::Revisoes::Revisor do
  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account) }
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }
  let(:revisao) do
    Autonomia::Guide::Revisao.new(account: account, user: create(:user, account: account), titulo: 'Perdidas', pedido: 'Por quê', selecao: {})
  end

  before do
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'chave-de-teste' }))
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
  end

  def mensagem(texto, tipo = :incoming)
    create(:message, conversation: conversa, account: account, inbox: conversa.inbox, message_type: tipo, content: texto,
                     sender: tipo == :incoming ? conversa.contact : revisao.user)
  end

  def revisar(trecho, id)
    allow(cliente).to receive(:create)
      .and_return({ text: { categoria: 'Preço', motivo: 'Achou caro', trecho: trecho, mensagem: id }.to_json, usage: {} })
    described_class.new(revisao).revisar(conversa)
  end

  it 'guarda o trecho, a mensagem e quem disse' do
    dita = mensagem("O concorrente\nfaz por metade do preço")

    expect(revisar('concorrente faz por metade do preço', dita.id))
      .to include('trecho' => 'concorrente faz por metade do preço', 'mensagem' => dita.id, 'disse' => 'cliente')
  end

  it 'acha a mensagem certa quando a IA aponta outra' do
    outra = mensagem('Bom dia', :outgoing)
    dita = mensagem('Está caro')

    expect(revisar('Está caro', outra.id)).to include('mensagem' => dita.id, 'disse' => 'cliente')
  end

  it 'não guarda o trecho que ninguém escreveu, e fica com o motivo' do
    dita = mensagem('Está caro')

    expect(revisar('Vou processar vocês', dita.id)).to eq({ 'categoria' => 'Preço', 'motivo' => 'Achou caro' })
  end

  it 'sem trecho, fica só o motivo' do
    mensagem('Oi')

    expect(revisar('', nil)).to eq({ 'categoria' => 'Preço', 'motivo' => 'Achou caro' })
  end
end
