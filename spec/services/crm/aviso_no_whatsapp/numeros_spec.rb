require 'rails_helper'

# #4010: de onde o aviso pode sair, sem ir ao motor.
RSpec.describe Crm::AvisoNoWhatsapp::Numeros do
  let(:account) { create(:account) }
  let(:numeros) { described_class.new(account) }

  before do
    allow(Waha::Config).to receive(:enabled?).and_return(true)
    allow(Waha::Client).to receive(:new).and_raise('não vai ao motor')
  end

  def pelo_celular(session: '5511999990000', conectada_em: 1.minute.ago, **conexao)
    inbox = create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => session }).inbox
    Waha::Conexao.create!(account: account, inbox: inbox, conectada_em: conectada_em, **conexao)
    inbox
  end

  def oficial
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', phone_number: '+5511988887777', sync_templates: false,
                              validate_provider_config: false).inbox
  end

  it 'sem caixa nenhuma, ou só com uma caixa API que não é do WhatsApp, não há de onde mandar' do
    create(:channel_api, account: account)

    expect(numeros.alcanca?('+5511987654321')).to be(false)
  end

  it 'com um número no ar, alcança' do
    pelo_celular

    expect(numeros.alcanca?('+5511987654321')).to be(true)
  end

  it 'visto há mais de 25 minutos, caído, com motivo, com o conector desligado ou sem login: não alcança', :aggregate_failures do
    [{ conectada_em: 26.minutes.ago }, { conectada_em: nil }, { caiu_em: 1.minute.ago }, { motivo: 'banned' },
     { conector_desligado_em: 1.minute.ago }].each do |conexao|
      inbox = pelo_celular(**conexao)
      expect([conexao, Waha::Conexao.no_ar?(inbox)]).to eq([conexao, false])
    end
    inbox = pelo_celular
    Waha::Conexoes::EstadoDaSessao.sem_login!(inbox.id)
    expect(described_class.new(account).algum_no_ar?).to be(false)
    Waha::Conexoes::EstadoDaSessao.com_login!(inbox.id)
  end

  it 'o motor sem resposta limpa a queda, mas não faz o número parecer no ar' do
    pelo_celular(conectada_em: 40.minutes.ago, caiu_em: nil)

    expect(numeros.algum_no_ar?).to be(false)
  end

  it 'o oficial vale com o modelo aprovado e sem reautorização pendente', :aggregate_failures do
    inbox = oficial
    allow(Crm::AvisoNoWhatsapp::Modelo).to receive(:aprovado).and_return(nil)
    expect(described_class.new(account).algum_no_ar?).to be(false)

    allow(Crm::AvisoNoWhatsapp::Modelo).to receive(:aprovado).and_return({ name: 'aviso_do_direct_v1', lang_code: 'pt_BR' })
    expect(described_class.new(account).algum_no_ar?).to be(true)

    inbox.channel.prompt_reauthorization!
    expect(described_class.new(account).algum_no_ar?).to be(false)
  end

  it 'o número de uma caixa da empresa é recusado, com ou sem o nono dígito', :aggregate_failures do
    pelo_celular(session: '551199990000')
    oficial

    expect(numeros.alcanca?('+5511999990000')).to be(false)
    expect(numeros.da_empresa?('+5511988887777')).to be(true)
    expect(numeros.da_empresa?('+5511987654321')).to be(false)
    expect(numeros.da_empresa?('sem número')).to be(false)
  end

  it 'na caixa em que alguém conectou outro celular, só o motor sabe o número', :aggregate_failures do
    inbox = pelo_celular
    Waha::Conexoes::NumeroTrocado.registrar!(inbox.id, { 'id' => '5521977776666@c.us' }, '5511999990000')
    motor = instance_double(Waha::Client, get_session: { 'status' => 'WORKING', 'me' => { 'id' => '5521977776666@c.us' } })
    allow(Waha::Client).to receive(:new).and_return(motor)

    expect(numeros.da_empresa?('+5511999990000')).to be(false)
    expect(numeros.da_empresa?('+5521977776666')).to be(false)
    expect(numeros.da_empresa?('+5521977776666', perguntar_ao_motor: true)).to be(true)
    Redis::Alfred.delete(Waha::Conexoes::NumeroTrocado.chave(inbox.id))
  end
end
