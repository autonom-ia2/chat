require 'rails_helper'

# #4085: "a Bruna entrou de férias, passa tudo pro Caio". O Guia passa e fica sabendo em que caixa o Caio não está.
RSpec.describe Autonomia::Guide::ForaDaCaixa do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:caio) { create(:user, account: conta, role: :agent, name: 'Caio') }
  let(:caixa) { create(:inbox, account: conta, name: 'Vendas') }
  let!(:conversa) { create(:conversation, account: conta, inbox: caixa) }

  def passar(para: caio, por: admin, **corpo)
    Autonomia::Guide::Acoes.new(account: conta, user: por)
                           .executar('POST conversations/:conversation_id/assignments',
                                     { caminho: { conversation_id: conversa.display_id }, corpo: { assignee_id: para.id, **corpo } })
  end

  def passar_varias(*conversas, por: admin, tipo: 'Conversation')
    corpo = { type: tipo, ids: conversas.map(&:display_id), fields: { assignee_id: caio.id } }
    Autonomia::Guide::Acoes.new(account: conta, user: por).executar('POST bulk_actions', { corpo: corpo })
  end

  it 'passa a conversa e conta que a pessoa não está na caixa', :aggregate_failures do
    resultado = passar

    expect(resultado.ok).to be(true)
    expect(conversa.reload.assignee).to eq(caio)
    expect(resultado.aviso).to include('Caio', "user_id #{caio.id}", "caixa \"Vendas\" (inbox_id #{caixa.id})", conversa.display_id.to_s)
  end

  it 'o aviso é verdade: a conversa não aparece para a pessoa até ela entrar na caixa', :aggregate_failures do
    passar
    lista = -> { Conversations::PermissionFilterService.new(conta.conversations, caio, conta).perform }

    expect(lista.call).to be_empty
    Autonomia::Guide::Acoes.new(account: conta, user: admin).executar('POST inbox_members', { corpo: { inbox_id: caixa.id, user_ids: [caio.id] } })
    expect(lista.call).to contain_exactly(conversa)
    expect(passar.aviso).to be_nil
  end

  it 'não diz nada para quem está na caixa ou administra, nem ao tirar o responsável', :aggregate_failures do
    expect(passar(para: admin).aviso).to be_nil
    expect(passar(assignee_id: nil).aviso).to be_nil
    create(:inbox_member, inbox: caixa, user: caio)
    expect(passar.aviso).to be_nil
  end

  it 'em várias de uma vez, junta por caixa só as que faltam', :aggregate_failures do
    suporte = create(:inbox, account: conta, name: 'Suporte')
    dele = create(:inbox, account: conta, name: 'Balcão')
    create(:inbox_member, inbox: dele, user: caio)
    outra = create(:conversation, account: conta, inbox: suporte)
    certa = create(:conversation, account: conta, inbox: dele)

    aviso = passar_varias(conversa, outra, certa).aviso

    expect(aviso).to include('"Vendas"', '"Suporte"')
    expect(aviso).not_to include('Balcão')
  end

  it 'não conta a quem pede a caixa que essa pessoa não alcança' do
    atendente = create(:user, account: conta, role: :agent)

    expect(passar_varias(conversa, por: atendente).aviso).to be_nil
  end

  it 'em massa de contatos, não fala das conversas de mesmo número' do
    expect(passar_varias(conversa, tipo: 'Contact').aviso).to be_nil
  end

  it 'a falha do aviso não impede passar a conversa', :aggregate_failures do
    allow(described_class).to receive(:new).and_raise(ActiveRecord::StatementInvalid)

    expect(passar.ok).to be(true)
    expect(conversa.reload.assignee).to eq(caio)
  end
end
