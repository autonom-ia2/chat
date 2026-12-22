require 'rails_helper'

# #4012: a boas-vindas de quem chega pelo link do Direct sai no lugar da saudação da caixa, nunca as duas.
RSpec.describe MessageTemplates::HookExecutionService do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:porta) { create(:instagram_porta, :link, account: account, inbox: inbox) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  before do
    account.enable_features!('instagram_portas_de_entrada')
    inbox.update!(greeting_enabled: true, greeting_message: 'Oi, tudo bem?')
  end

  def automaticas(marca)
    create(:message, account: account, inbox: inbox, conversation: conversation, sender: conversation.contact,
                     additional_attributes: marca ? { Instagram::Portas::Chegada::MARCA => marca } : {})
    conversation.messages.template.order(:id).pluck(:content)
  end

  it 'pelo link, só a boas-vindas; sem o link, só a saudação', :aggregate_failures do
    expect(automaticas(porta.id)).to eq([porta.mensagem])

    conversation.messages.destroy_all
    expect(automaticas(nil)).to eq(['Oi, tudo bem?'])
  end

  it 'a boas-vindas desligada ou a flag desligada devolvem a saudação', :aggregate_failures do
    porta.update!(ligada: false)
    expect(automaticas(porta.id)).to eq(['Oi, tudo bem?'])

    conversation.messages.destroy_all
    porta.update!(ligada: true)
    account.disable_features!('instagram_portas_de_entrada')
    expect(automaticas(porta.id)).to eq(['Oi, tudo bem?'])
  end

  it 'fora do horário, a pessoa também recebe o aviso, uma vez, mesmo com a boas-vindas saindo antes, no clique', :aggregate_failures do
    inbox.update!(working_hours_enabled: true, out_of_office_message: 'Voltamos amanhã.')
    inbox.working_hours.today.update!(closed_all_day: true)
    expect(automaticas(porta.id)).to eq([porta.mensagem, 'Voltamos amanhã.'])

    conversation.messages.destroy_all
    Instagram::Portas::BoasVindas.new(porta, conversation).mandar!
    2.times { expect(automaticas(porta.id)).to eq([porta.mensagem, 'Voltamos amanhã.']) }
  end
end
