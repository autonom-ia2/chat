require 'rails_helper'

# #3330 — a regra única do nome que ninguém escreveu.
describe Waha::NomeAutomatico do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:contato) do
    build(:contact, account: account, phone_number: '+5511900000001',
                    custom_attributes: { 'waha_whatsapp_jid' => '5511900000001@c.us', 'waha_whatsapp_lid' => '111222333@lid' })
  end

  describe '.automatico?' do
    [
      nil, '', '  ',
      '5511900000001@c.us', '5511900000001@s.whatsapp.net', '5511900000001:12@s.whatsapp.net', '111222333@lid', '999@lid',
      '5511900000001', '+5511900000001', '+55 11 90000-0001', ' +55 11 90000-0001 ',
      'Contato do WhatsApp', 'WhatsApp contact'
    ].each do |nome|
      it("#{nome.inspect} é automático") { expect(described_class.automatico?(nome, contato)).to be(true) }
    end

    [
      'Maria', 'maria@c.us', 'Maria 5511900000001', 'Maria 5511900000001@c.us', '111222333@lid (cliente)', 'maria@empresa.com',
      '+5511900000002', '+55 11 90000-0002', '(11) 90000-0001', '24 Horas', '123456789-987654@g.us',
      'Contato do WhatsApp da loja'
    ].each do |nome|
      it("#{nome.inspect} é nome de alguém") { expect(described_class.automatico?(nome, contato)).to be(false) }
    end

    it 'reconhece o número do código que o conector guardou, mesmo diferente do telefone (nono dígito)' do
      contato.assign_attributes(phone_number: '+5531900000001', custom_attributes: { 'waha_whatsapp_jid' => '553100000001@c.us' })

      expect(described_class.automatico?('+55 31 0000-0001', contato)).to be(true)
    end
  end

  describe '.escolher' do
    it 'prefere a agenda, depois o perfil, depois o telefone formatado' do
      expect(described_class.escolher(contato, agenda: 'Maria da Agenda', perfil: 'Mari').to_a).to eq(['Maria da Agenda', :agenda])
      expect(described_class.escolher(contato, agenda: '', perfil: 'Mari').to_a).to eq(['Mari', :perfil])
      expect(described_class.escolher(contato).to_a).to eq(['+55 11 90000-0001', :telefone])
    end

    it 'pula o código que o próprio chat2you pode ter salvo na agenda do celular' do
      escolha = described_class.escolher(contato, agenda: '111222333@lid', perfil: 'Mari')

      expect(escolha.nome).to eq('Mari')
    end

    it 'sem telefone, usa um texto neutro no idioma da conta' do
      sem_telefone = build(:contact, account: account, phone_number: nil, custom_attributes: { 'waha_whatsapp_lid' => '111222333@lid' })

      expect(described_class.escolher(sem_telefone).to_a).to eq(['Contato do WhatsApp', :sem_telefone])
    end

    it 'corta o nome no limite da coluna' do
      expect(described_class.escolher(contato, perfil: 'a' * 300).nome.size).to eq(ApplicationRecord::MAX_STRING_COLUMN_LENGTH)
    end
  end

  describe '.telefone' do
    {
      '5511900000001' => '+55 11 90000-0001',
      '553180000001' => '+55 31 8000-0001',
      '14155552671' => '+1 415-555-2671',
      '5511' => '+5511'
    }.each do |digitos, formatado|
      it("#{digitos} vira #{formatado}") { expect(described_class.telefone(digitos)).to eq(formatado) }
    end
  end
end
