require 'rails_helper'

# #4143: os três modelos do lembrete pedidos à Meta assim que a conta liga. A Meta é falsa.
RSpec.describe Carteira::Renovacao::ModelosDoAvisoJob do
  let(:account) { conta_com_carteira }
  let(:oficial) { caixa_oficial(account) }
  let(:client) { instance_double(Whatsapp::Templates::MetaClient) }

  before do
    allow(Whatsapp::Templates::MetaClient).to receive(:new).and_return(client)
    allow(client).to receive(:create) do |corpo|
      Whatsapp::Templates::MetaClient::Outcome.new(template: corpo.merge('id' => SecureRandom.hex(4), 'status' => 'PENDING'), created: true)
    end
  end

  def nomes
    Array(oficial.channel.reload.message_templates).pluck('name')
  end

  it 'com o custo autorizado, pede os três uma vez só' do
    ligar_lembrete(account, caixa: oficial)
    autorizar_custo(account)

    2.times { described_class.perform_now(account.id) }

    expect(nomes).to eq(%w[renovacao_aviso_30_dias_v1 renovacao_aviso_15_dias_v1 renovacao_aviso_7_dias_v1])
  end

  it 'sem a autorização, com o lembrete desligado ou no WhatsApp do celular, não pede nada' do
    ligar_lembrete(account, caixa: oficial)
    described_class.perform_now(account.id)
    autorizar_custo(account)
    config = Carteira::RenovacaoConfig.find_by(account_id: account.id)
    config.update!(aviso_ligado_em: nil)
    described_class.perform_now(account.id)
    config.update!(aviso_ligado_em: Time.current, aviso_inbox: caixa_do_celular(account))
    described_class.perform_now(account.id)

    expect(client).not_to have_received(:create)
  end

  it 'com a Meta fora do ar, tenta de novo depois' do
    ligar_lembrete(account, caixa: oficial)
    autorizar_custo(account)
    allow(client).to receive(:create).and_raise(Whatsapp::Templates::MetaClient::Unreachable)

    expect { described_class.perform_now(account.id) }.to have_enqueued_job(described_class).with(account.id)
  end
end
