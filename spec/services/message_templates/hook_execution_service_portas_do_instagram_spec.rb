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

  it 'com a conversa encerrada, sai uma vez, quando a pessoa escreve, sem a saudação e sem tomar o lugar da resposta', :aggregate_failures do
    conversation.update!(status: :resolved)
    Instagram::Portas::Chegada.abriu!(porta, conversation.contact_inbox.source_id)
    expect(conversation.messages).to be_empty

    expect(automaticas(porta.id)).to eq([porta.mensagem])
    expect(automaticas(nil)).to eq([porta.mensagem])
    # Quem responde pela plataforma ainda vê as duas mensagens da pessoa à espera de resposta.
    recentes = conversation.messages.reorder(:id).to_a
    expect(Autonomia::Agents::Operate::RajadaDoCliente.mensagens(recentes)).to eq(recentes.select(&:incoming?))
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
