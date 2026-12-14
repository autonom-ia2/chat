require 'rails_helper'

describe ConversaCanal::CopiaEncaminhada do
  let(:conversation) { create(:conversation) }
  let(:prefixo) { Waha::EcoDoCelular::PREFIXO }

  def mensagem(content, atributos = {})
    create(:message, conversation: conversation, account: conversation.account, inbox: conversation.inbox,
                     message_type: :outgoing, content: content, content_attributes: atributos)
  end

  it 'o eco antigo do celular vai sem o prefixo do conector (#1941)' do
    eco = mensagem("#{prefixo}\n\nOi, tudo bem?", external_echo: true)

    expect(described_class.new(eco).envios.first[:content]).to eq('Oi, tudo bem?')
  end

  it 'o eco que era só o prefixo não vira mensagem vazia' do
    eco = mensagem(prefixo, external_echo: true)

    expect(described_class.new(eco).envios).to eq([])
  end

  it 'mensagem do painel que começa igual ao prefixo vai inteira' do
    painel = mensagem("#{prefixo}\n\nTexto do painel")

    expect(described_class.new(painel).envios.first[:content]).to eq("#{prefixo}\n\nTexto do painel")
  end

  it 'lista que chegou vai com o texto do balão, sem as opções escritas no fim (#3327)' do
    opcoes = { 'kind' => 'list', 'text' => 'Como podemos ajudar?', 'sections' => [{ 'options' => [{ 'title' => 'Vendas' }] }] }
    com_texto = mensagem("Como podemos ajudar?\n\nOpções:\n- Vendas", received_options: opcoes)
    so_opcoes = mensagem("Opções:\n- Vendas", received_options: opcoes.merge('text' => ''))

    expect(described_class.new(com_texto).envios.first[:content]).to eq('Como podemos ajudar?')
    expect(described_class.new(so_opcoes).envios.first[:content]).to eq("Opções:\n- Vendas")
  end

  it 'foto com botões e sem legenda vai sem legenda (#3327)' do
    opcoes = { 'kind' => 'buttons', 'text' => '', 'sections' => [{ 'options' => [{ 'title' => 'Sim' }] }] }
    foto = mensagem("Opções:\n- Sim", received_options: opcoes)
    foto.attachments.create!(account_id: foto.account_id, file_type: :image,
                             file: { io: StringIO.new('x'), filename: 'foto.png', content_type: 'image/png' })

    envio = described_class.new(foto.reload).envios.first
    expect(envio[:content]).to be_blank
    expect(envio[:attachments].size).to eq(1)
  end

  it 'lista que chegou num grupo vai sem quem falou e sem as opções (#3327 com #3355)' do
    canal = create(:channel_api, account: conversation.account, additional_attributes: { 'provider' => 'waha', 'session' => 's1' })
    grupo = create(:conversation, account: conversation.account, inbox: canal.inbox)
    original = "👥 *Ana (123456789012345@lid)*\n\nComo podemos ajudar?"
    opcoes = { 'kind' => 'list', 'text' => original, 'sections' => [{ 'options' => [{ 'title' => 'Vendas' }] }] }
    lista = create(:message, conversation: grupo, account: grupo.account, inbox: grupo.inbox, message_type: :incoming,
                             content: "#{original}\n\nOpções:\n- Vendas", content_attributes: { received_options: opcoes })

    expect(described_class.new(lista).envios.first[:content]).to eq('Como podemos ajudar?')
  end

  it 'eco sem o prefixo vai como está' do
    eco = mensagem('Resposta pelo celular', external_echo: true)

    expect(described_class.new(eco).envios.first[:content]).to eq('Resposta pelo celular')
  end
end
