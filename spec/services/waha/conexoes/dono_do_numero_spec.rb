require 'rails_helper'

# #3407 frente D: de quem é o número no motor, pelos conectores da sessão.
RSpec.describe Waha::Conexoes::DonoDoNumero do
  let(:account) { create(:account) }
  let(:config) { class_double(Waha::Config, chatwoot_base_url: 'https://painel.example') }
  let(:sessao) { '5511900000001' }
  let(:dono) { described_class.new(sessao, account: account, config: config) }

  def caixa(conta)
    create(:channel_api, account: conta, additional_attributes: { 'provider' => 'waha', 'session' => sessao }).inbox
  end

  def conector(inbox: nil, url: 'https://painel.example/', account_id: inbox&.account_id)
    { 'id' => 'app', 'app' => 'chatwoot',
      'config' => { 'url' => url, 'accountId' => account_id, 'inboxIdentifier' => inbox&.channel&.identifier }.compact }
  end

  it 'livre: a sessão não tem conector' do
    expect(dono.dono([{ 'app' => 'brazilian-phone-numbers' }]).caso).to eq(:livre)
  end

  it 'sobra: só conectores deste painel de caixas que não existem mais, de qualquer conta' do
    morto = conector(account_id: 0).deep_merge('config' => { 'inboxIdentifier' => 'apagada' })
    expect(dono.dono([morto]).caso).to eq(:sobra)
  end

  it 'conector que não diz de qual caixa é, ou cuja conta não bate com a da caixa, nunca é sobra' do
    expect(dono.dono([conector(account_id: 0)]).caso).to eq(:fora)

    viva = caixa(create(:account))
    expect(dono.dono([conector(inbox: viva, account_id: 0)]).caso).to eq(:fora)
  end

  it 'esta conta: diz qual é a outra caixa viva, e a caixa que pergunta não conta' do
    outra = caixa(account)
    perguntando = caixa(account)

    resposta = dono.dono([conector(inbox: outra), conector(inbox: perguntando)], menos: perguntando)
    expect(resposta.to_a).to eq([:esta_conta, outra])
    expect(dono.dono([conector(inbox: perguntando)], menos: perguntando).caso).to eq(:sobra)
  end

  it 'outra conta: não diz qual é a caixa' do
    expect(dono.dono([conector(inbox: caixa(create(:account)))]).to_a).to eq([:outra_conta, nil])
  end

  it 'fora: o conector é de outro sistema, ou a sessão é do WhatsApp Híbrido' do
    expect(dono.dono([conector(inbox: caixa(account), url: 'https://outro.example')]).caso).to eq(:fora)

    oficial = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false,
                                        validate_provider_config: false).inbox
    WhatsappHybrid::Connection.create!(account: account, inbox: oficial, session_name: sessao)
    expect(dono.dono([]).caso).to eq(:fora)
  end
end
