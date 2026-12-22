require 'rails_helper'

# #4009: quando a conta pergunta se alguém é próximo.
RSpec.describe Crm::Relacao::Pergunta do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:segue) { { 'social_instagram_is_business_follow_user' => true } }
  let(:contact) { create(:contact, account: account, additional_attributes: segue) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }

  before { account.enable_features!('contato_relacao', 'agente_sabe_quem_fala') }

  # Sem remetente é o traço `:bot_message`: com `sender: nil`, a fábrica põe uma pessoa.
  def saida(*, **)
    create(:message, *, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, content: 'Vem sim!', **)
  end

  def em_aberto? = described_class.new(Contact.find(contact.id)).em_aberto?

  it 'pergunta quando a conta segue a pessoa e alguém da equipe já escreveu a ela' do
    saida(sender: create(:user, account: account))

    expect(em_aberto?).to be(true)
  end

  it 'a resposta pelo aplicativo do Instagram também conta' do
    saida(:bot_message, content_attributes: { external_echo: true })

    expect(em_aberto?).to be(true)
  end

  it 'a mensagem que falhou não chegou à pessoa: não conta' do
    saida(sender: create(:user, account: account), status: :failed)

    expect(em_aberto?).to be(false)
  end

  it 'robô, automação e nota interna não são conversa da equipe' do
    saida(sender: create(:agent_bot, account: account))
    saida(:bot_message)
    saida(sender: create(:user, account: account), private: true)

    expect(em_aberto?).to be(false)
  end

  it 'não pergunta se a conta não segue, se não se sabe, se já responderam ou com a flag desligada', :aggregate_failures do
    saida(sender: create(:user, account: account))

    [false, nil].each do |valor|
      contact.update!(additional_attributes: { 'social_instagram_is_business_follow_user' => valor }.compact)
      expect(em_aberto?).to be(false)
    end

    contact.update!(additional_attributes: segue, relacao_marcada_em: Time.current)
    expect(em_aberto?).to be(false)

    contact.update!(relacao_marcada_em: nil)
    account.disable_features!('agente_sabe_quem_fala')
    expect(em_aberto?).to be(false)
  end
end
