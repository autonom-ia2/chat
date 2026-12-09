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
end
