require 'rails_helper'

# #3564: o endereço real de um telefone, como o WhatsApp devolve pela sessão da caixa.
describe Waha::Ligacoes::Motor do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:client) { instance_double(Waha::Client) }
  let(:motor) { described_class.new(channel.inbox, client: client) }

  describe '#endereco_do_numero' do
    def respondeu(resposta)
      allow(client).to receive(:check_contact_exists).and_return(resposta)
    end

    it 'pergunta pela sessão da caixa, com prazo maior que a espera do motor por uma sessão desconectada' do
      respondeu({ 'numberExists' => true, 'chatId' => '551187654321@c.us' })

      expect(motor.endereco_do_numero('5511987654321')).to eq('551187654321@c.us')
      expect(client).to have_received(:check_contact_exists).with(phone: '5511987654321', session: 's1', timeout: 12, max_retries: 0)
    end

    it 'o número sem WhatsApp: nil' do
      respondeu({ 'numberExists' => false, 'chatId' => nil })

      expect(motor.endereco_do_numero('5511987654321')).to be_nil
    end

    it 'resposta fora do formato não diz nada do número: InvalidResponse' do
      respondeu('ok')
      expect { motor.endereco_do_numero('5511987654321') }.to raise_error(Waha::Client::InvalidResponse)

      respondeu({ 'numberExists' => true, 'chatId' => '' })
      expect { motor.endereco_do_numero('5511987654321') }.to raise_error(Waha::Client::InvalidResponse)
    end

    it 'o erro do motor chega como veio, para quem liga decidir (422 é a caixa desconectada)' do
      allow(client).to receive(:check_contact_exists).and_raise(Waha::Client::Error.new('x', status: 422))

      expect { motor.endereco_do_numero('5511987654321') }.to raise_error(Waha::Client::Error) { |erro| expect(erro.status).to eq(422) }
    end
  end
end
