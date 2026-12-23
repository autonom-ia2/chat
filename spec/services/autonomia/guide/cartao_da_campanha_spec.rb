require 'rails_helper'

# #4085: o cartão de confirmação da campanha conta um item por linha, e o que ele mostra é o que sai.
RSpec.describe Autonomia::Guide::CartaoDaCampanha do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:etiqueta) { conta.labels.create!(title: 'vip') }

  before { conta.update!(reporting_timezone: 'America/Sao_Paulo') }

  def descrever(acao, caminho: nil, corpo: {}, usuario: admin)
    I18n.with_locale(:pt_BR) do
      Autonomia::Guide::Acoes.new(account: conta, user: usuario)
                             .descrever(acao, { descricao: 'Mandar a campanha.', caminho: caminho, corpo: corpo }.compact)
    end
  end

  def rotulo(campo) = TemplateFields::Catalog.label(campo, locale: :pt_BR)

  def pessoa(nome, telefone, **resto)
    create_labelled_contact(account: conta, label: etiqueta, name: nome, phone_number: telefone).tap { |contato| contato.update!(resto) }
  end

  describe 'campanha nova' do
    let(:caixa) { create(:inbox, account: conta, name: 'Vendas', channel: create(:channel_sms, account: conta)) }
    let(:corpo) do
      { title: 'Natal', inbox_id: caixa.id, message: "Oi {{contact.first_name}}!\nTem presente.",
        audience: [{ type: 'Label', id: etiqueta.id }], scheduled_at: '2030-12-24T13:00:00Z' }
    end

    it 'conta canal, para quem, quando e a mensagem, um por linha e na hora da conta', :aggregate_failures do
      pessoa('Ana', '+5511911110001')
      pessoa('Bia', '+5511911110002')
      pessoa('Bloqueada', '+5511911110003', blocked: true)
      pessoa('Só e-mail', nil, email: 'so@example.org')

      texto = descrever('POST campaigns', corpo: corpo)

      expect(texto[:detalhe]).to eq(<<~TEXTO.chomp)
        Campanha: Natal
        Canal: Vendas (SMS)
        Para quem: até 2 pessoas com a etiqueta "vip"
        Quando: terça-feira, 24/12/2030, às 10:00

        Mensagem que o cliente recebe:
        Oi [#{rotulo('cliente.primeiro_nome')}]!
        Tem presente.
      TEXTO
      expect(texto[:ajustes]).to eq(0)
    end

    it 'sem hora, diz que sai agora' do
      expect(descrever('POST campaigns', corpo: corpo.except(:scheduled_at))[:detalhe]).to include("\nQuando: agora, assim que você confirmar\n")
    end

    it 'sem etiqueta, diz que ninguém recebe' do
      expect(descrever('POST campaigns', corpo: corpo.merge(audience: []))[:detalhe]).to include('Para quem: ninguém')
    end

    it 'não monta campanha na conta nem revela caixa ou etiqueta de outra conta', :aggregate_failures do
      outra = create(:account)
      corpo_de_fora = corpo.merge(inbox_id: create(:inbox, account: outra, name: 'Caixa alheia').id,
                                  audience: [{ type: 'Label', id: outra.labels.create!(title: 'segredo').id }])

      expect(descrever('POST campaigns', corpo: corpo_de_fora)[:detalhe]).not_to include('alheia', 'segredo')
      expect(conta.campaigns.count).to eq(0)
    end
  end

  it 'no WhatsApp Oficial mostra o modelo que sai, e não o campo mensagem', :aggregate_failures do
    canal = create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    canal.inbox.update!(name: 'Loja')
    pessoa('Com telefone', '+5511911110001')
    pessoa('Sem telefone', nil, email: 'nada@example.org')
    create(:contact_inbox, inbox: canal.inbox, contact: pessoa('Só no WhatsApp', nil), source_id: 'BR.abc123')
    create(:contact_inbox, inbox: canal.inbox, contact: pessoa('Número sem identidade', nil), source_id: '5511911110009')
    detalhe = descrever('POST campaigns', corpo: {
                          title: 'Entrega', inbox_id: canal.inbox.id, message: 'texto que não sai', audience: [{ type: 'Label', id: etiqueta.id }],
                          template_params: { name: 'sample_shipping_confirmation', language: 'id', processed_params: { body: { '1' => '3' } } }
                        })[:detalhe]

    expect(detalhe).to include('Canal: Loja (WhatsApp Oficial)', 'Para quem: até 2 pessoas com a etiqueta "vip"',
                               "Mensagem que o cliente recebe:\nPaket Anda sudah dikirim. Paket akan sampai dalam 3 hari kerja.")
    expect(detalhe).not_to include('texto que não sai')
  end

  it 'no site, diz quem vê e quando aparece' do
    site = create(:inbox, account: conta, name: 'Página', channel: create(:channel_widget, account: conta))
    detalhe = descrever('POST campaigns', corpo: { title: 'Ajuda', inbox_id: site.id, message: 'Precisa de ajuda?', enabled: true,
                                                   trigger_rules: { url: 'https://loja.test', time_on_page: 10 } })[:detalhe]

    expect(detalhe).to eq(<<~TEXTO.chomp)
      Campanha: Ajuda
      Canal: Página (site)
      Para quem: quem visitar https://loja.test
      Quando: 10 segundos depois que a pessoa abrir a página

      Mensagem que o cliente recebe:
      Precisa de ajuda?
    TEXTO
  end

  it 'no WhatsApp API lê a hora no fuso da conta, como o envio' do
    caixa = create_whatsapp_api_inbox(account: conta, name: 'Balcão')
    detalhe = descrever('POST whatsapp_api_campaigns', corpo: { title: 'Volta', inbox_id: caixa.id, message_body: 'Olá {{contact.name}}',
                                                                scheduled_at: '2030-12-24T10:00',
                                                                audience: [{ type: 'Label', id: etiqueta.id }] })[:detalhe]

    expect(detalhe).to include('Canal: Balcão (WhatsApp do celular)', 'Quando: terça-feira, 24/12/2030, às 10:00',
                               "Mensagem que o cliente recebe:\nOlá [#{rotulo('cliente.nome')}]")
  end

  describe 'WhatsApp API' do
    let(:caixa) { create_whatsapp_api_inbox(account: conta) }

    it 'aceita o público em texto JSON e ignora um id que a rota não tem', :aggregate_failures do
      antiga = create_whatsapp_api_campaign(account: conta, user: admin, inbox: caixa, label: etiqueta)
      corpo = { title: 'Nova', inbox_id: caixa.id, message_body: 'Oi', scheduled_at: '2030-12-24T10:00',
                audience: [{ type: 'Label', id: etiqueta.id }].to_json }
      detalhe = descrever('POST whatsapp_api_campaigns', caminho: { id: antiga.id }, corpo: corpo)[:detalhe]

      expect(detalhe).to include('Campanha: Nova', 'com a etiqueta "vip"')
      expect(detalhe).not_to include(antiga.title)
    end

    it 'cancelar antes da hora diz para quem ela ia' do
      agendada = create_whatsapp_api_campaign(account: conta, user: admin, inbox: caixa, label: etiqueta)
      pessoa('Ana', '+5511911110001')

      expect(descrever('POST whatsapp_api_campaigns/:id/cancel', caminho: { id: agendada.id })[:detalhe])
        .to include('Para quem: até 1 pessoa com a etiqueta "vip"')
    end
  end

  # As campanhas da Automação dizem o público com "todos os contatos" e etiquetas de fora.
  it 'conta todos os contatos, menos a etiqueta de fora' do
    canal = create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    pessoa('De fora', '+5511911110001')
    create(:contact, account: conta, phone_number: '+5511911110002')
    detalhe = descrever('POST campaigns', corpo: { title: 'Todos', inbox_id: canal.inbox.id,
                                                   audience: [{ type: 'AllContacts' }, { type: 'ExcludeLabel', id: etiqueta.id }] })[:detalhe]

    expect(detalhe).to include('Para quem: até 1 pessoa, de todos os seus contatos, menos quem tem a etiqueta "vip"')
  end

  it 'mostra o modelo inteiro: foto, texto, rodapé e botões' do
    partes = [{ 'type' => 'HEADER', 'format' => 'IMAGE' }, { 'type' => 'BODY', 'text' => 'Oi {{1}}, chegou!' },
              { 'type' => 'FOOTER', 'text' => 'Loja Centro' },
              { 'type' => 'BUTTONS', 'buttons' => ['Quero', 'Agora não'].map { |nome| { 'type' => 'QUICK_REPLY', 'text' => nome } } }]
    canal = create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    canal.update!(message_templates: [{ 'name' => 'chegou', 'language' => 'pt_BR', 'status' => 'APPROVED', 'components' => partes }])
    parametros = { name: 'chegou', language: 'pt_BR', processed_params: { body: { '1' => '{{contact.first_name}}' } } }
    detalhe = descrever('POST campaigns', corpo: { title: 'Chegou', inbox_id: canal.inbox.id, template_params: parametros })[:detalhe]

    expect(detalhe).to end_with(<<~TEXTO.chomp)
      Mensagem que o cliente recebe:
      [Foto]
      Oi [#{rotulo('cliente.primeiro_nome')}], chegou!
      Loja Centro
      Botões: Quero, Agora não
    TEXTO
  end

  # As variáveis do público valem no envio por cima das do modelo: o cartão mostra as que saem.
  it 'para um público salvo, mostra as variáveis que saem', :aggregate_failures do
    canal = create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    publico = conta.campaign_imports.create!(user: admin, status: :completed, mode: 'single_label', name: 'Clientes', campaign_name: 'Clientes',
                                             channels: { 'whatsapp' => { 'enabled' => true, 'count' => 1284 } })
    corpo = { channel: 'whatsapp_cloud', campaign_import_id: publico.id,
              campaign: { title: 'Entrega', inbox_id: canal.inbox.id, variable_bindings: { '1' => { source: 'fixed', value: '20' } },
                          template_params: { name: 'sample_shipping_confirmation', language: 'id', processed_params: { body: { '1' => '10' } } } } }
    detalhe = descrever('POST campaign_journey/campaigns', corpo: corpo)[:detalhe]

    expect(detalhe).to include('Para quem: até 1.284 pessoas do público Clientes', 'dalam 20 hari kerja')
    expect(detalhe).not_to include('dalam 10')
  end

  it 'com duas versões, mostra as duas' do
    caixa = create(:inbox, account: conta, channel: create(:channel_sms, account: conta))
    corpo = { channel: 'sms', campaign: { title: 'Teste', inbox_id: caixa.id, message: '10% hoje',
                                          duas_versoes: { criterio: 'respostas', segunda: { message_body: '20% hoje' } } } }

    expect(descrever('POST campaign_journey/campaigns', corpo: corpo)[:detalhe])
      .to end_with("Uma parte dos clientes recebe:\n10% hoje\n\nA outra parte recebe:\n20% hoje")
  end

  it 'variável em formato inesperado não derruba o cartão' do
    corpo = { channel: 'sms', campaign: { title: 'Teste', message: 'Oi', variable_bindings: { '1' => '20' }, template_params: 'x' } }

    expect(descrever('POST campaign_journey/campaigns', corpo: corpo)[:detalhe]).to include('Campanha: Teste')
  end

  describe 'campanha que já existe' do
    # O `:id` do e-mail é o de email_campaigns: antes, o cartão procurava em campaigns e podia dizer o nome de outra.
    let(:email) { create(:email_campaign, account: conta, name: 'Boletim', subject: 'Novidades para {{ nome }}', body_html: corpo) }
    let(:corpo) do
      '<html><head><title>x</title><style>p{}</style></head><body><p>Oi <b>{{ primeiro_nome }}</b>!</p><p>Frete grátis até sexta.</p>' \
        '<div class="footer-locked"><a href="{{ unsubscribe_url }}">Descadastrar</a></div></body></html>'
    end

    before { create_list(:email_campaign_recipient, 2, email_campaign: email) }

    it 'mandar o e-mail agora diz o assunto e quantas pessoas', :aggregate_failures do
      create(:campaign, account: conta, id: email.id, title: 'Outra campanha')
      detalhe = descrever('POST email_campaigns/campaigns/:id/send_now', caminho: { id: email.id })[:detalhe]

      expect(detalhe).to eq(<<~TEXTO.chomp)
        Campanha: Boletim
        Canal: E-mail (sender@example.org)
        Para quem: até 2 pessoas que ainda não receberam
        Quando: agora, assim que você confirmar
        Assunto: Novidades para [#{rotulo('cliente.nome')}]

        Começo do e-mail:
        Oi [#{rotulo('cliente.primeiro_nome')}]!
        Frete grátis até sexta.
      TEXTO
    end

    it 'apagar não diz quando sai' do
      detalhe = descrever('DELETE email_campaigns/campaigns/:id', caminho: { id: email.id })[:detalhe]

      expect(detalhe).to include('Campanha: Boletim').and(satisfy { |texto| texto.exclude?('Quando:') })
    end

    it 'de outra conta, não revela nada' do
      alheia = create(:email_campaign, name: 'Sigilo')

      expect(descrever('DELETE email_campaigns/campaigns/:id', caminho: { id: alheia.id })[:detalhe]).not_to include('Sigilo')
    end

    it 'quem não alcança as campanhas não lê o conteúdo pelo cartão' do
      agente = create(:user, account: conta, role: :agent)

      expect(descrever('DELETE email_campaigns/campaigns/:id', caminho: { id: email.id }, usuario: agente)[:detalhe])
        .not_to include('Boletim')
    end
  end
end
