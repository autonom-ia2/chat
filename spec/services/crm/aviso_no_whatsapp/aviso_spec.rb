require 'rails_helper'

# #4010: o que o aviso diz e para onde leva.
RSpec.describe Crm::AvisoNoWhatsapp::Aviso do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account, contact: create(:contact, account: account, name: 'Mari')) }

  around { |example| I18n.with_locale(:pt_BR) { with_modified_env(FRONTEND_URL: 'https://painel.example/') { example.run } } }

  def aviso(caso, conta: account)
    described_class.new(conta, 'caso' => caso, 'conversation_id' => conversation.id, 'inbox_id' => 9)
  end

  it 'a compra e o preço: o que aconteceu, sem dizer quem, e o link da conversa', :aggregate_failures do
    link = "https://painel.example/app/accounts/#{account.id}/conversations/#{conversation.display_id}"

    expect(aviso('wants').mensagem).to eq("Alguém quer comprar no seu Instagram.\nToque para responder: #{link}")
    expect(aviso('price').mensagem).to eq("Alguém perguntou um preço no seu Instagram.\nToque para responder: #{link}")
  end

  it 'o Direct parado leva à caixa, e os Anúncios, ao painel', :aggregate_failures do
    expect(aviso('direct_stopped').mensagem).to include('Ninguém está respondendo o seu Direct', "/app/accounts/#{account.id}/settings/inboxes/9")
    expect(aviso('summary')).to have_attributes(frase: 'O resumo dos anúncios de ontem', caminho: "#{account.id}/campaigns/meta-ads?aba=resultado")
    expect(aviso('alert').frase).to be_present
  end

  it 'entre outros, diz o tipo e a hora no fuso da conta, sem dizer quem', :aggregate_failures do
    account.update!(reporting_timezone: 'America/Sao_Paulo')
    link = "https://painel.example/app/accounts/#{account.id}/conversations/#{conversation.display_id}"
    travel_to(Time.utc(2026, 12, 24, 18)) do
      as = ->(hora) { described_class.new(account, 'caso' => 'wants', 'conversation_id' => conversation.id, 'em' => hora.to_f) }

      expect(as[Time.utc(2026, 12, 24, 17, 20)].linha).to eq("Quis comprar, às 14:20: #{link}")
      expect(as[Time.utc(2026, 12, 24, 2, 5)].linha).to eq("Quis comprar, ontem às 23:05: #{link}")
    end
  end

  it 'todo caso tem o seu tipo, nos dois idiomas' do
    tipos = %w[pt_BR en].product(%w[wants price direct_stopped summary alert]).map do |idioma, caso|
      I18n.t("meta_ads_sale.whatsapp.recent.#{caso}", locale: idioma, raise: true)
    end
    expect(tipos.uniq.size).to eq(10)
  end

  it 'a conversa apagada ou de outra conta não aparece: sem frase, e o link abre o painel' do
    outra = create(:account)

    expect(aviso('wants', conta: outra)).to have_attributes(frase: nil, link: "https://painel.example/app/accounts/#{outra.id}/dashboard")
  end
end
