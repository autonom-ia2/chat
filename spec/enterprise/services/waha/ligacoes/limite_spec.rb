require 'rails_helper'

# #3509: o limite opcional de ligações feitas por dia na caixa WAHA.
describe Waha::Ligacoes::Limite do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:limite) { described_class.new(inbox) }

  def ligacao(direcao = :outgoing, quando = Time.current, id = SecureRandom.hex(4))
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: id,
                  direction: direcao, status: 'completed', created_at: quando)
  end

  it 'vem desligado: sem limite, nunca esgota' do
    3.times { ligacao }

    expect(limite.por_dia).to be_nil
    expect(limite.esgotado?).to be(false)
  end

  it 'ligado, conta só as feitas de hoje nesta caixa; as recebidas nunca entram' do
    limite.mudar!(2)
    ligacao
    ligacao(:incoming)
    ligacao(:outgoing, 2.days.ago)

    expect(limite.feitas_hoje).to eq(1)
    expect(limite.esgotado?).to be(false)

    ligacao
    expect(limite.esgotado?).to be(true)
  end

  it 'mudar: o número fica entre 1 e 999, nulo desliga e a chave da caixa continua' do
    limite.mudar!(0)
    expect(described_class.new(inbox.reload).por_dia).to eq(1)

    limite.mudar!(5000)
    expect(described_class.new(inbox.reload).por_dia).to eq(999)

    limite.mudar!(nil)
    expect(described_class.new(inbox.reload).por_dia).to be_nil
    expect(channel.reload.additional_attributes).to include('c2y_calls' => true)
    expect(channel.additional_attributes).not_to have_key(described_class::CHAVE)
  end

  it 'o dia é o do fuso da caixa' do
    inbox.update!(timezone: 'America/Sao_Paulo')
    limite.mudar!(1)

    travel_to(Time.zone.parse('2026-12-10 01:00:00 UTC')) do
      # Agora são 22h do dia 09 em São Paulo (01h do dia 10 em UTC): a ligação das 20h conta.
      ligacao(:outgoing, Time.zone.parse('2026-12-09 23:00:00 UTC'))
      expect(limite.esgotado?).to be(true)
    end

    travel_to(Time.zone.parse('2026-12-10 04:00:00 UTC')) do
      # 01h do dia 10 em São Paulo: o dia virou e a contagem zera.
      expect(limite.esgotado?).to be(false)
    end
  end

  describe 'a vez reservada enquanto o motor chama (#3509, revisão)' do
    after { Redis::Alfred.delete("waha:ligacao:limite:reservas:#{inbox.id}") }

    it 'sem limite, sempre há vez e nada fica reservado' do
      expect(limite.reservar('r1')).to be(true)
      expect(Redis::Alfred.get("waha:ligacao:limite:reservas:#{inbox.id}")).to be_nil
    end

    it 'dois no último lugar do dia: só o primeiro passa; liberada, a vez volta' do
      limite.mudar!(2)
      ligacao

      expect(limite.reservar('r1')).to be(true)
      expect(described_class.new(inbox).reservar('r2')).to be(false)

      limite.liberar('r1')
      expect(described_class.new(inbox).reservar('r2')).to be(true)
    end

    it 'a reserva esquecida (o processo caiu) vence sozinha' do
      limite.mudar!(1)
      limite.reservar('r1')

      travel(described_class::RESERVA_VALE + 1) do
        expect(described_class.new(inbox).reservar('r2')).to be(true)
      end
    end

    it 'a trava ocupada por muito tempo: não há vez, sem passar do limite' do
      limite.mudar!(5)
      Redis::Alfred.set("waha:ligacao:limite:trava:#{inbox.id}", 'outro', nx: true, ex: 5)
      allow(Waha::Ligacoes::Trava).to receive(:sleep)

      expect(limite.reservar('r1')).to be(false)
    ensure
      Redis::Alfred.delete("waha:ligacao:limite:trava:#{inbox.id}")
    end
  end
end
