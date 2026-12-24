require 'rails_helper'

# #4147: a resposta fala do seguro, e a ficha passa para outro WhatsApp entre a consulta e o envio. A resposta não sai para o número novo,
# e a conversa segue: o turno é refeito, ou a equipe assume. Os dados são fictícios.
RSpec.describe Autonomia::Agents::Operate::ChunkedDeliveryJob, :aggregate_failures, :um_turno do
  include_context 'with crm responsible agent'

  let(:inbox) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 'corretora' }).inbox }
  let(:codigo) { '700000000001@lid' }
  let(:contact) do
    create(:contact, account: account, custom_attributes: { 'waha_whatsapp_chat_id' => '5511900000031@c.us', 'waha_whatsapp_lid' => codigo })
  end
  let(:destino) { Autonomia::Agents::Operate::DestinoDoSeguro }
  let(:posse) { Autonomia::Agents::Operate::PosseDoTurno }
  let(:mensagem) { cliente_escreve('Até quando vale meu seguro?') }
  let(:meta) { { 'posse' => 'settle-1', **destino.no_meta(da_consulta) } }
  let(:da_consulta) do
    Carteira::Confirmacao.mostrou?(conversation.contact_inbox, account)
    destino.marca(conversation)
  end
  let(:pedacos) do
    [{ 'text' => 'Seu seguro vale até 10 de março.', 'type' => 'text', 'delay_ms' => 900 },
     { 'text' => 'Quer que eu veja a renovação?', 'type' => 'text', 'delay_ms' => 900 }]
  end

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'true') { example.run }
  end

  before do
    contrato!
    conversation.update!(additional_attributes: { 'autonomia_debounce' => { 'pending_message_id' => mensagem.id, 'at' => Time.current.to_f } })
    posse.tomar?(conversation.id, mensagem.id, vinculo_da_porta.id, dono: 'settle-1')
    clear_enqueued_jobs
  end

  after { Redis::Alfred.delete(format(destino::REFEITO, conversa: conversation.id, mensagem: mensagem.id)) }

  def pedaco!(indice = 0)
    described_class.perform_now(conversation.id, vinculo_da_porta.id, mensagem.id, pedacos, indice, meta)
  end

  def outro_whatsapp! = contact.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '5511900000099@c.us' })

  # O mesmo WhatsApp, que passa a ser chamado pelo código.
  def pelo_codigo! = Waha::ContactChatId.store!(Contact.find(contact.id), codigo)

  it 'o mesmo destino: a resposta sai inteira' do
    pedaco!
    pedaco!(1)
    expect(respostas.count).to eq(2)
  end

  it 'o mesmo WhatsApp mudou de endereço antes do 1º pedaço: nada sai, e o turno é refeito uma vez' do
    meta
    pelo_codigo!
    pedaco!

    expect(respostas).to be_empty
    expect(settles_na_fila.size).to eq(1)
    expect(conversation.reload).not_to be_bot_handoff_waiting
  end

  it 'passou a outro número antes do 1º pedaço: nada sai, e a equipe assume' do
    meta
    outro_whatsapp!
    pedaco!

    expect(respostas).to be_empty
    expect(settles_na_fila).to be_empty
    expect(conversation.reload).to be_bot_handoff_waiting
  end

  it 'o turno já foi refeito uma vez, e o destino segue outro: não refaz de novo, a equipe assume' do
    meta
    pelo_codigo!
    pedaco!
    outro_whatsapp!
    pedaco!

    expect(respostas).to be_empty
    expect(settles_na_fila.size).to eq(1)
    expect(conversation.reload).to be_bot_handoff_waiting
  end

  it 'mudou depois do 1º pedaço: o resto não sai, e a equipe assume' do
    pedaco!
    outro_whatsapp!
    pedaco!(1)

    expect(respostas.count).to eq(1)
    expect(settles_na_fila).to be_empty
    expect(conversation.reload).to be_bot_handoff_waiting
  end

  it 'a ficha foi juntada a outra, e tem dois WhatsApp nesta caixa: nada sai' do
    meta
    create(:contact_inbox, contact: contact, inbox: inbox)
    pedaco!

    expect(respostas).to be_empty
    expect(settles_na_fila.size).to eq(1)
  end

  it 'o turno que não consultou os seguros não muda' do
    outro_whatsapp!
    described_class.perform_now(conversation.id, vinculo_da_porta.id, mensagem.id, pedacos, 0, { 'posse' => 'settle-1' })
    expect(respostas.count).to eq(1)
  end

  it 'a marca não mostra o número' do
    expect(da_consulta).not_to include('5511900000031')
  end
end
