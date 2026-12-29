require 'rails_helper'

# As conversas da revisão que a pessoa ainda abre, pelo nome do cliente (#4082).
RSpec.describe Autonomia::Guide::Revisoes::Visiveis do
  let(:account) { create(:account) }
  let(:agente) { create(:user, account: account, role: :agent) }

  def conversa(**contato)
    create(:conversation, account: account, contact: create(:contact, account: account, **contato))
  end

  def revisao(user, conversas)
    Autonomia::Guide::Revisao.new(account: account, user: user, resultados: conversas.map { |uma| { 'conversa_id' => uma.id } })
  end

  it 'traz o nome do cliente e, sem nome, o telefone' do
    com_nome = conversa(name: 'Renata Bastos')
    sem_nome = conversa(name: '', phone_number: '+5511987654321')
    administrador = create(:user, account: account, role: :administrator)

    expect(described_class.de(revisao(administrador, [com_nome, sem_nome])))
      .to eq(com_nome.id => 'Renata Bastos', sem_nome.id => '+5511987654321')
  end

  it 'deixa de fora a conversa que a pessoa não abre' do
    minha = conversa(name: 'Renata Bastos')
    create(:inbox_member, inbox: minha.inbox, user: agente)

    expect(described_class.de(revisao(agente, [minha, conversa(name: 'Outra')]))).to eq(minha.id => 'Renata Bastos')
  end
end
