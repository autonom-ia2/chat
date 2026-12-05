require 'rails_helper'

# #3329 — o nome marcado vira o código da pessoa só no texto que vai ao conector. O `content` nunca tem o código.
describe Waha::MarcacaoNoGrupo do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => '5511900000000' })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:grupo) { create(:contact, account: account, identifier: '120363000000000001@g.us') }
  let(:conversation) { create(:conversation, inbox: inbox, account: account, contact: grupo) }
  let(:ana) { { 'id' => '100000000000001@lid', 'text' => '@Ana' } }
  let(:ana_souza) { { 'id' => '100000000000002@lid', 'text' => '@Ana Souza (final 0002)' } }

  before { account.enable_features!(Waha::RichNative::FLAG) }

  def mensagem(content, marcacoes, conversa: conversation, atributos: {}, **)
    create(:message, message_type: :outgoing, content: content, conversation: conversa, inbox: conversa.inbox, account: conversa.account,
                     content_attributes: { 'whatsapp_mentions' => marcacoes, **atributos }, **)
  end

  def ao_conector(message, evento: :message_created, **dados)
    saidas = []
    allow(WebhookJob).to receive(:perform_later) { |_url, payload, tipo, **| saidas << payload if tipo == :api_inbox_webhook }
    WebhookListener.instance.public_send(evento, Events::Base.new(evento, Time.zone.now, message: message, **dados))
    saidas.sole
  end

  def texto_no_whatsapp(content, *marcacoes, **)
    ao_conector(mensagem(content, marcacoes, **))[:content_attributes]['waha_text']
  end

  # O que o conector procura em grupo (parseMentionsFromText do motor), para provar que ele acha o que mandamos.
  def achados_pelo_conector(texto)
    texto.scan(/(?:^|\s)@(\d{6,15}@lid|\d{7,15}(?!@lid))\b/).flatten
  end

  it 'o conector recebe o código, e a mensagem guardada continua com o nome' do
    payload = ao_conector(mensagem('@Ana Souza (final 0002) pode ver?', [ana_souza]))

    expect(payload[:content_attributes]['waha_text']).to eq('@100000000000002@lid pode ver?')
    expect(payload[:content]).to eq('@Ana Souza (final 0002) pode ver?')
    expect(Message.last.content_attributes.keys).to eq(['whatsapp_mentions'])
  end

  it 'várias pessoas, repetidas, em linhas diferentes e com pontuação, junto da formatação' do
    texto = texto_no_whatsapp("@Ana, veja **isto**\n\n- @Ana Souza (final 0002)\n- fale com @Ana!", ana, ana_souza)

    expect(texto).to include('*isto*')
    expect(achados_pelo_conector(texto)).to eq(%w[100000000000001@lid 100000000000002@lid 100000000000001@lid])
    expect(texto).not_to include('Ana')
  end

  it 'em grupo que usa telefone, vão só os dígitos' do
    texto = texto_no_whatsapp('oi @+55 11 90000-0003', { 'id' => '5511900000003@c.us', 'text' => '@+55 11 90000-0003' })

    expect(texto).to eq('oi @5511900000003')
    expect(achados_pelo_conector(texto)).to eq(['5511900000003'])
  end

  it 'só troca onde o conector reconhece; no resto, o nome sai como texto comum' do
    ['e-mail@Ana', '@Anabela', '@Ana2', '(@Ana)', '**@Ana** oi', '*oi @Ana*', '`@Ana`', '@Ana\\_'].each do |texto|
      expect(texto_no_whatsapp(texto, ana)).not_to include('100000000000001')
    end
  end

  it 'ignora marcação malformada' do
    ['x@lid', '123@lid', '1234567890123456@lid', '120363000000000001@g.us', '100000000000001@lid oi', 'all', nil].each do |id|
      expect(texto_no_whatsapp('@Ana oi', { 'id' => id, 'text' => '@Ana' })).to eq('@Ana oi')
    end
    expect(texto_no_whatsapp('Ana @ oi', { 'id' => ana['id'], 'text' => '@' }, { 'id' => ana['id'], 'text' => 'Ana' }, 'texto')).to eq('Ana @ oi')
  end

  it 'o "@all" digitado à mão fica como está' do
    expect(texto_no_whatsapp('@all e @Ana', ana)).to eq('@all e @100000000000001@lid')
  end

  it 'na legenda de uma foto também' do
    message = mensagem('@Ana olha', [ana])
    message.attachments.create!(account_id: account.id, file_type: :image,
                                file: { io: StringIO.new('x'), filename: 'foto.png', content_type: 'image/png' })

    expect(ao_conector(message)[:content_attributes]).to include('waha_text' => '@100000000000001@lid olha', 'waha_media_as_media' => true)
  end

  describe 'o que não muda' do
    it 'conversa comum na mesma caixa' do
      payload = ao_conector(mensagem('@Ana oi', [ana], conversa: create(:conversation, inbox: inbox, account: account)))

      expect(payload).to include(content: '@Ana oi', content_attributes: include('waha_text' => '@Ana oi'))
    end

    it 'nota privada, conta sem a flag e caixa API que não é do WAHA: nem o `waha_text` sai' do
      outra = create(:channel_api, account: account, webhook_url: 'https://outro.example/webhook').inbox
      saidas = [ao_conector(mensagem('@Ana oi', [ana], private: true)),
                ao_conector(mensagem('@Ana oi', [ana], conversa: create(:conversation, inbox: outra, account: account, contact: grupo)))]
      account.disable_features!(Waha::RichNative::FLAG)
      saidas << ao_conector(mensagem('@Ana oi', [ana], conversa: Conversation.find(conversation.id)))

      expect(saidas.pluck(:content)).to eq(['@Ana oi'] * 3)
      expect(saidas.map { |payload| payload[:content_attributes].key?('waha_text') }).to eq([false] * 3)
    end

    it 'caixa híbrida: grupo, mas não é a caixa WAHA comum' do
      hibrida = create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false)
      conversa = create(:conversation, inbox: hibrida.inbox, account: account, contact: grupo)

      expect(described_class.vale?(conversa)).to be(false)
      expect(described_class.com_codigos('@Ana oi', mensagem('@Ana oi', [ana], conversa: conversa))).to eq('@Ana oi')
    end

    it 'mensagem de grupo sem marcação não fala com o motor e sai igual' do
      allow(Waha::Client).to receive(:new).and_raise('o envio não pode perguntar nada ao motor')

      expect(texto_no_whatsapp('oi @Ana')).to eq('oi @Ana')
      expect(texto_no_whatsapp('oi @Ana', ana)).to eq('oi @100000000000001@lid')
    end
  end

  it 'respondendo a uma lista que chegou, a opção sai igual ao título, e a marcação do resto vira código (#3327)' do
    recebidas = { 'kind' => 'list', 'text' => 'Como ajudar?', 'sections' => [{ 'options' => [{ 'id' => '1', 'title' => '1) *Vendas*' }] }] }
    lista = create(:message, message_type: :incoming, conversation: conversation, inbox: inbox, account: account,
                             content_attributes: { 'received_options' => recebidas })

    expect(texto_no_whatsapp("1) *Vendas*\n\n@Ana, **veja**", ana, atributos: { 'in_reply_to' => lista.id }))
      .to eq("1) *Vendas*\n\n@100000000000001@lid, *veja*")
  end

  describe 'editar' do
    it 'tira a marcação, e a atualização não chega ao conector como reenvio' do
      message = mensagem('@Ana oi', [ana], atributos: { 'external_error' => nil })
      Waha::RichNative::Edits.apply!(message, content: '@Ana tchau', author: Waha::RichNative::Edits.user_author(1))

      expect(message.reload.content_attributes).not_to have_key('whatsapp_mentions')
      expect(Waha::RichNative::SilentUpdate.silent?(
               'content' => ['@Ana oi', '@Ana tchau'],
               'content_attributes' => [{ 'whatsapp_mentions' => [ana] }, { 'edit_history' => [{}], 'edited_at' => 'agora' }]
             )).to be(true)
    end
  end

  describe 'tentar de novo' do
    it 'o conector recebe o texto com a marcação no pedido de reenvio, e só nele' do
      reenviada = mensagem('@Ana oi', [ana], atributos: { 'external_error' => nil })
      mudancas = { 'content_attributes' => [{}, reenviada.content_attributes.to_h] }
      payload = ao_conector(reenviada, evento: :message_updated, previous_changes: mudancas)

      expect(payload[:content_attributes]['waha_text']).to eq('@100000000000001@lid oi')
      expect(ao_conector(mensagem('@Ana oi', [ana]), evento: :message_updated)[:content_attributes]).not_to have_key('waha_text')
    end

    it 'sem marcação, o pedido de reenvio segue igual' do
      message = mensagem('oi', [], atributos: { 'external_error' => nil })

      expect(ao_conector(message, evento: :message_updated)[:content_attributes]).not_to have_key('waha_text')
    end
  end
end
