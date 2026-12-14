require 'rails_helper'

# #3326 — qual período a tela oferece e quais a pessoa pode escolher.
RSpec.describe Waha::Trazidas::Periodo do
  include_context 'with caixa que voltou'

  let(:periodo) { described_class.new(caixa) }

  def dias(intervalo)
    [intervalo.inicio, intervalo.fim]
  end

  describe '#queda' do
    it 'começa na última vez em que a caixa foi vista conectada, e não na primeira em que foi vista fora' do
      expect(dias(periodo.queda)).to eq([caiu, voltou])
    end

    it 'junta as quedas ainda não trazidas, da mais antiga à última volta' do
      queda(caixa, desde: agora - 50.days, ate: agora - 45.days)
      expect(dias(periodo.queda)).to eq([agora - 50.days, voltou])
    end

    it 'a que já foi trazida não é oferecida de novo; a que parou no meio é' do
      trazida = trazida_em_andamento(situacao: :parou)
      expect(periodo.queda).to be_present

      trazida.update!(situacao: :pronta)
      expect(described_class.new(caixa).queda).to be_nil
    end

    it 'para em 90 dias, e depois de trazida não volta a ser oferecida' do
      Waha::Conexao.where(inbox_id: caixa.id).delete_all
      queda(caixa, desde: agora - 120.days, ate: voltou)
      expect(dias(periodo.queda)).to eq([agora - 90.days, voltou])

      trazida_em_andamento(situacao: :pronta, periodo_inicio: agora - 90.days)
      travel_to(agora + 2.days)
      expect(described_class.new(caixa).queda).to be_nil
    end

    it 'falha curta, que o motor resolveu sozinho, não é queda' do
      Waha::Conexao.where(inbox_id: caixa.id).delete_all
      Waha::Conexao.create!(account_id: account.id, inbox_id: caixa.id, conectada_em: voltou - 12.minutes, caiu_em: voltou - 5.minutes,
                            voltou_em: voltou)
      expect(periodo.queda).to be_nil
    end

    describe 'a caixa que já estava fora na primeira conferência (a linha não tem conectada_em)' do
      let(:vista_fora) { agora - 3.days }
      let(:conversa) { create(:conversation, account: account, inbox: caixa) }

      before do
        Waha::Conexao.where(inbox_id: caixa.id).delete_all
        Waha::Conexao.create!(account_id: account.id, inbox_id: caixa.id, caiu_em: vista_fora, confirmada_em: vista_fora + 10.minutes,
                              voltou_em: voltou)
        Waha::Conexao.create!(account_id: account.id, inbox_id: caixa.id, conectada_em: voltou)
      end

      def recebida(hora, conversation: conversa, **atributos)
        create(:message, account: account, inbox: caixa, conversation: conversation, message_type: :incoming, created_at: hora, **atributos)
      end

      it 'começa na última mensagem que um cliente mandou e chegou ao vivo antes de ela ser vista fora' do
        recebida(vista_fora - 2.days)
        recebida(vista_fora - 5.hours)
        expect(dias(periodo.queda)).to eq([vista_fora - 5.hours, voltou])
      end

      it 'a mensagem trazida, a nossa e a da conversa Integração WhatsApp não provam que a caixa funcionava' do
        recebida(vista_fora - 2.days)
        recebida(vista_fora - 1.hour, additional_attributes: { Waha::Trazida::CHAVE => 1 })
        create(:message, account: account, inbox: caixa, conversation: conversa, message_type: :outgoing, created_at: vista_fora - 2.hours)
        integracao = create(:conversation, account: account, inbox: caixa,
                                           contact: create(:contact, account: account, identifier: Waha::IntegracaoDoConector::IDENTIFIER))
        recebida(vista_fora - 3.hours, conversation: integracao)

        expect(dias(periodo.queda)).to eq([vista_fora - 2.days, voltou])
      end

      it 'sem mensagem de cliente antes, a caixa nunca funcionou: o primeiro QR Code não é volta de queda' do
        create(:message, account: account, inbox: caixa, conversation: conversa, message_type: :outgoing, created_at: vista_fora - 2.hours)
        expect(periodo.queda).to be_nil
      end

      it 'a trazida que começou depois da última mensagem do cliente não cobre o começo da queda' do
        recebida(vista_fora - 1.day)
        trazida = trazida_em_andamento(situacao: :pronta, periodo_inicio: vista_fora - 2.hours, periodo_fim: voltou)
        expect(dias(described_class.new(caixa).queda)).to eq([vista_fora - 1.day, voltou])

        trazida.update!(periodo_inicio: vista_fora - 1.day)
        expect(described_class.new(caixa).queda).to be_nil
      end

      it 'a queda de antes do registro junta com as registradas depois' do
        recebida(vista_fora - 5.hours)
        queda(caixa, desde: voltou + 10.minutes, ate: voltou + 40.minutes)
        travel_to(voltou + 1.hour)
        expect(dias(described_class.new(caixa).queda)).to eq([vista_fora - 5.hours, voltou + 40.minutes])
      end
    end
  end

  describe '#escolhido' do
    it '7 e 30 dias param nos 10 minutos mais recentes, que são do caminho ao vivo' do
      expect(dias(periodo.escolhido('7'))).to eq([agora - 7.days, agora - 10.minutes])
      expect(dias(periodo.escolhido('30'))).to eq([agora - 30.days, agora - 10.minutes])
    end

    it 'logo depois da volta, vai até a volta' do
      travel_to(voltou + 2.minutes)
      expect(periodo.escolhido('7').fim).to eq(voltou)
    end

    it 'desde um dia começa à meia-noite no fuso da conta, de 90 dias atrás até hoje' do
      fuso = Crm::Timezone::Resolver.new(account: account).zone_or_default
      [0, 90].each do |atras|
        dia = agora.in_time_zone(fuso).to_date - atras
        expect(periodo.escolhido('dia', dia: dia.iso8601).inicio).to eq(dia.in_time_zone(fuso))
      end
    end

    it 'o mesmo da última vez' do
      trazida_em_andamento(situacao: :pronta, periodo_inicio: agora - 15.days, periodo_fim: agora - 12.days)
      expect(dias(periodo.escolhido('anterior'))).to eq([agora - 15.days, agora - 12.days])
    end
  end
end
