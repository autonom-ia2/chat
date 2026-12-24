require 'rails_helper'

# #4010: o que o aviso diz e para onde leva.
RSpec.describe Crm::AvisoNoWhatsapp::Aviso do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account, contact: create(:contact, account: account, name: 'Mari')) }
  let(:message) { create(:message, account: account, conversation: conversation, message_type: :incoming, content: "quero sim!\ncomo faço?") }

  around { |example| I18n.with_locale(:pt_BR) { with_modified_env(FRONTEND_URL: 'https://painel.example/') { example.run } } }

  def aviso(caso, conta: account)
    described_class.new(conta, 'caso' => caso, 'conversation_id' => conversation.id, 'message_id' => message.id, 'inbox_id' => 9)
  end

  it 'a compra e o preço: quem é, o que disse, numa linha só, e o link da conversa', :aggregate_failures do
    link = "https://painel.example/app/accounts/#{account.id}/conversations/#{conversation.display_id}"

    expect(aviso('wants').mensagem).to eq("Mari quer comprar: “quero sim! como faço?”\nToque para responder: #{link}")
    expect(aviso('price').frase).to eq('Mari perguntou um preço: “quero sim! como faço?”')
  end

  it 'sem texto na mensagem, fica só o título' do
    message.update!(content: nil)

    expect(aviso('wants').frase).to eq('Mari quer comprar')
  end

  it 'o Direct parado leva à caixa, e os Anúncios, ao painel', :aggregate_failures do
    expect(aviso('direct_stopped').mensagem).to include('Ninguém está respondendo o seu Direct', "/app/accounts/#{account.id}/settings/inboxes/9")
    expect(aviso('summary')).to have_attributes(frase: 'O resumo dos anúncios de ontem', caminho: "#{account.id}/campaigns/meta-ads?aba=resultado")
    expect(aviso('alert').frase).to be_present
  end

  it 'a conversa apagada ou de outra conta não aparece: sem frase, e o link abre o painel' do
    outra = create(:account)

    expect(aviso('wants', conta: outra)).to have_attributes(frase: nil, link: "https://painel.example/app/accounts/#{outra.id}/dashboard")
  end
end
