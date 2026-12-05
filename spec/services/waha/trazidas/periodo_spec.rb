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
