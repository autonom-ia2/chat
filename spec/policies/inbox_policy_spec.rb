# frozen_string_literal: true

require 'rails_helper'

RSpec.describe InboxPolicy, type: :policy do
  subject(:inbox_policy) { described_class }

  let(:account) { create(:account) }

  let(:administrator) { create(:user, :administrator, account: account) }
  let(:agent) { create(:user, account: account) }
  let(:inbox) { create(:inbox) }
  let(:administrator_context) { { user: administrator, account: account, account_user: account.account_users.first } }
  let(:agent_context) { { user: agent, account: account, account_user: account.account_users.first } }

  permissions :create?, :destroy?, :update?, :set_agent_bot? do
    context 'when administrator' do
      it { expect(inbox_policy).to permit(administrator_context, inbox) }
    end

    context 'when agent' do
      it { expect(inbox_policy).not_to permit(agent_context, inbox) }
    end
  end

  # #3763: ler a tela de configuração da caixa (a parte Depois de 24 horas inclusive) é de quem a vê, não só de quem muda.
  permissions :settings? do
    let(:account_user_of) { ->(user) { user.account_users.find_by(account: account) } }
    let(:caixa) { create(:inbox, account: account) }

    before { Current.account = account }
    after { Current.reset }

    it 'permits the administrator' do
      Current.user = administrator
      expect(inbox_policy).to permit({ user: administrator, account: account, account_user: account_user_of.call(administrator) }, caixa)
    end

    it 'permits a member of the inbox, who cannot change it' do
      create(:inbox_member, user: agent, inbox: caixa)
      Current.user = agent
      context = { user: agent, account: account, account_user: account_user_of.call(agent) }

      expect(inbox_policy).to permit(context, caixa)
      expect(described_class.new(context, caixa).update?).to be(false)
    end

    it 'refuses an agent who does not see the inbox' do
      Current.user = agent
      expect(inbox_policy).not_to permit({ user: agent, account: account, account_user: account_user_of.call(agent) }, caixa)
    end
  end

  permissions :index? do
    context 'when administrator' do
      it { expect(inbox_policy).to permit(administrator_context, inbox) }
    end

    context 'when agent' do
      it { expect(inbox_policy).to permit(agent_context, inbox) }
    end
  end
end
