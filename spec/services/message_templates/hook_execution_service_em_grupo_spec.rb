require 'rails_helper'

# #3332 — a saudação e o aviso de fora do horário não saem em conversa de grupo do WhatsApp, e continuam saindo na conversa
# individual da mesma caixa. A mensagem do cliente passa pelo callback real (Message#execute_message_template_hooks).
RSpec.describe MessageTemplates::HookExecutionService do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_api, account: account).inbox }
  let(:saudacao) { 'Olá! Já vamos te atender.' }
  let(:aviso) { 'Estamos fora do horário. Voltamos amanhã às 9h.' }

  def conversa_com(chat_id)
    contact = create(:contact, account: account, custom_attributes: { 'waha_whatsapp_chat_id' => chat_id })
    contact_inbox = create(:contact_inbox, contact: contact, inbox: inbox, source_id: SecureRandom.uuid)
    create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox)
  end

  def automaticas_depois_de(chat_id, texto: 'Oi')
    conversation = conversa_com(chat_id)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: texto)
    conversation.messages.where(message_type: :template).pluck(:content)
  end

  describe 'saudação' do
    before { inbox.update!(greeting_enabled: true, greeting_message: saudacao) }

    it 'não sai no grupo' do
      expect(automaticas_depois_de('120363000000000000@g.us')).to be_empty
    end

    it 'sai na conversa individual, mesmo com um identificador de grupo escrito no texto' do
      expect(automaticas_depois_de('5511999999999@c.us', texto: '120363000000000000@g.us')).to eq([saudacao])
    end
  end

  describe 'aviso de fora do horário' do
    # Quinta-feira, 22h em São Paulo: a caixa (seg a sex, 9h às 17h) está fechada.
    around { |example| travel_to(Time.find_zone('America/Sao_Paulo').local(2026, 10, 15, 22, 0)) { example.run } }

    before { inbox.update!(timezone: 'America/Sao_Paulo', working_hours_enabled: true, out_of_office_message: aviso) }

    it 'não sai no grupo' do
      expect(inbox.out_of_office?).to be(true)
      expect(automaticas_depois_de('120363000000000000@g.us')).to be_empty
    end

    it 'sai na conversa individual' do
      expect(automaticas_depois_de('5511999999999@c.us')).to eq([aviso])
    end

    it 'o aviso pedido por quem passa a conversa (perform_if_applicable) segue a mesma regra' do
      grupo = conversa_com('120363000000000000@g.us')
      individual = conversa_com('5511999999999@c.us')

      [grupo, individual].each { |conversation| MessageTemplates::Template::OutOfOffice.perform_if_applicable(conversation) }

      expect(grupo.messages).to be_empty
      expect(individual.messages.pluck(:content)).to eq([aviso])
    end
  end
end
