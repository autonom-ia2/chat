require 'rails_helper'

RSpec.describe Crm::MetaAdsSaleAlert do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }

  def avisos(**atributos)
    described_class.new(account: account, user: user, **atributos)
  end

  it 'quem nunca mexeu recebe os três avisos, e nada é gravado por olhar', :aggregate_failures do
    escolhas = described_class.da_pessoa(account_id: account.id, user_id: user.id)

    expect(escolhas).to have_attributes(wants: true, price: true, direct_stopped: true, phone: nil)
    expect(described_class.count).to eq(0)
  end

  it 'lembra a escolha de cada pessoa, em cada conta', :aggregate_failures do
    avisos(price: false).save!
    outra_conta = create(:account)

    expect(described_class.da_pessoa(account_id: account.id, user_id: user.id)).to have_attributes(wants: true, price: false)
    expect(described_class.da_pessoa(account_id: outra_conta.id, user_id: user.id)).to have_attributes(price: true)
  end

  it 'tem uma linha por pessoa em cada conta', :aggregate_failures do
    avisos.save!

    expect(avisos).not_to be_valid
    expect { avisos.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it 'não guarda aviso de quem não é da conta, nem de quem saiu com a tela aberta', :aggregate_failures do
    abertos = avisos(phone: '+5511987654321')
    account.account_users.find_by!(user: user).destroy!

    expect(abertos).not_to be_valid
    expect(described_class.new(account: account, user: create(:user))).not_to be_valid
  end

  it 'guarda o WhatsApp só em E.164', :aggregate_failures do
    expect(avisos(phone: '+5511987654321')).to be_valid
    expect(avisos(phone: '11987654321')).not_to be_valid
  end

  describe 'o número de quem é da equipe sai junto' do
    before { avisos(phone: '+5511987654321').save! }

    it 'quando a pessoa sai da conta, sem mexer nas outras contas dela' do
      outra_conta = create(:account)
      create(:account_user, account: outra_conta, user: user)
      described_class.create!(account: outra_conta, user: user, phone: '+5511987654321')

      account.account_users.find_by!(user: user).destroy!

      expect(described_class.pluck(:account_id)).to eq([outra_conta.id])
    end

    it 'quando a pessoa é excluída' do
      user.destroy!

      expect(described_class.count).to eq(0)
    end

    it 'quando a conta é excluída' do
      Autonomia::ExclusaoDaConta.new(account).perform

      expect(described_class.count).to eq(0)
    end
  end
end
