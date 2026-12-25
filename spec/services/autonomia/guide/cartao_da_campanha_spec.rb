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

        Mensagem que o cliente recebe:
        Oi [#{rotulo('cliente.primeiro_nome')}]!
        Tem presente.
      TEXTO
      expect(texto[:mensagens]).to eq([{ titulo: 'Mensagem que o cliente recebe',
                                         texto: "Oi [#{rotulo('cliente.primeiro_nome')}]!\nTem presente." }])
      expect(texto[:frase]).to start_with('Mandar para até 2 pessoas com a etiqueta "vip" ')
      expect(texto[:ajustes]).to eq(0)
    end

    it 'com hora marcada, a frase diz o dia e o cartão diz que dá para cancelar', :aggregate_failures do
      pessoa('Ana', '+5511911110001')
      travel_to(Time.zone.parse('2030-12-01T12:00:00Z')) do
        expect(descrever('POST campaigns', corpo: corpo))
          .to include(frase: 'Mandar para até 1 pessoa com a etiqueta "vip" no dia 24/12 (terça), às 10h.', campanha: 'Natal',
                      volta: 'Dá para cancelar até a hora do envio.')
        expect(descrever('POST campaigns', corpo: corpo.merge(scheduled_at: '2030-12-24T13:30:00Z'))[:frase]).to end_with('às 10h30.')
        expect(descrever('POST campaigns', corpo: corpo.merge(scheduled_at: '2031-12-24T13:00:00Z'))[:frase]).to include('24/12/2031')
      end
    end

    it 'sem hora, diz que sai agora e não promete cancelar', :aggregate_failures do
      pessoa('Ana', '+5511911110001')
      texto = descrever('POST campaigns', corpo: corpo.except(:scheduled_at))

      expect(texto[:frase]).to eq('Mandar para até 1 pessoa com a etiqueta "vip" agora.')
      expect(texto.keys).not_to include(:alcance, :volta, :conserto)
    end

    it 'sem etiqueta, pede o público e o botão leva a escolher', :aggregate_failures do
      texto = descrever('POST campaigns', corpo: corpo.merge(audience: []))

      expect(texto[:detalhe]).to eq('Canal: Vendas (SMS)')
      expect(texto[:conserto]).to include(falta: 'Falta escolher quem vai receber.', rotulo: 'Dizer quem recebe',
                                          pedido: a_string_including('públicos e etiquetas'))
    end

    it 'mandar agora para ninguém também leva a escolher', :aggregate_failures do
      conserto = descrever('POST campaigns', corpo: corpo.except(:scheduled_at))[:conserto]

      expect(conserto).to include(falta: 'Hoje ninguém receberia esta campanha.', rotulo: 'Dizer quem recebe')
      expect(conserto.keys).not_to include(:mesmo_assim)
    end

    it 'etiqueta sem ninguém, com hora marcada, leva a escolher e deixa marcar assim mesmo', :aggregate_failures do
      texto = descrever('POST campaigns', corpo: corpo)

      expect(texto[:frase]).to start_with('Mandar a campanha "Natal" no dia 24/12')
      expect(texto[:detalhe]).to include('Para quem: ninguém com a etiqueta "vip" por enquanto', 'Tem presente.')
      expect(texto[:conserto]).to include(falta: 'Hoje ninguém receberia esta campanha.', rotulo: 'Dizer quem recebe',
                                          mesmo_assim: 'Agendar mesmo assim')
      expect(texto.keys).not_to include(:alcance)
    end

    it 'conta que falha ou demora não vira ninguém: diz quem recebe, e dá para mandar', :aggregate_failures do
      pessoa('Ana', '+5511911110001')
      allow(Contact).to receive(:campaign_reachable).and_raise(ActiveRecord::QueryCanceled)
      texto = descrever('POST campaigns', corpo: corpo.except(:scheduled_at))

      expect(texto[:frase]).to eq('Mandar para as pessoas com a etiqueta "vip" agora.')
      expect(texto[:detalhe]).to include('Campanha: Natal', 'Para quem: as pessoas com a etiqueta "vip" (não deu para contar agora)', 'Tem presente.')
      expect(texto.keys).not_to include(:conserto, :alcance)
      expect(texto.values.join).not_to include('ninguém')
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
    texto = descrever('POST campaigns', corpo: {
                        title: 'Entrega', inbox_id: canal.inbox.id, message: 'texto que não sai', audience: [{ type: 'Label', id: etiqueta.id }],
                        template_params: { name: 'sample_shipping_confirmation', language: 'id', processed_params: { body: { '1' => '3' } } }
                      })

    expect(texto[:frase]).to eq('Mandar para até 2 pessoas com a etiqueta "vip" agora.')
    expect(texto[:detalhe]).to include('Canal: Loja (WhatsApp oficial)',
                                       "Mensagem que o cliente recebe:\nPaket Anda sudah dikirim. Paket akan sampai dalam 3 hari kerja.")
    expect(texto[:detalhe]).not_to include('texto que não sai')
  end

  it 'no site, diz quem vê, quando aparece e que dá para desligar', :aggregate_failures do
    site = create(:inbox, account: conta, name: 'Página', channel: create(:channel_widget, account: conta))
    texto = descrever('POST campaigns', corpo: { title: 'Ajuda', inbox_id: site.id, message: 'Precisa de ajuda?', enabled: true,
                                                 trigger_rules: { url: 'https://loja.test', time_on_page: 10 } })

    expect(texto).to include(frase: 'Mandar a campanha.', volta: 'Dá para mudar ou desligar quando quiser.')
    expect(texto[:detalhe]).to eq(<<~TEXTO.chomp)
      Campanha: Ajuda
      Canal: Página (site)
      Para quem: quem visitar https://loja.test
      Quando: 10 segundos depois que a pessoa abrir a página

      Mensagem que o cliente recebe:
      Precisa de ajuda?
    TEXTO
  end

  it 'no WhatsApp API lê a hora no fuso da conta, como o envio', :aggregate_failures do
    caixa = create_whatsapp_api_inbox(account: conta, name: 'Balcão')
    texto = descrever('POST whatsapp_api_campaigns', corpo: { title: 'Volta', inbox_id: caixa.id, message_body: 'Olá {{contact.name}}',
                                                              scheduled_at: '2030-12-24T10:00',
                                                              audience: [{ type: 'Label', id: etiqueta.id }] })

    expect(texto[:frase]).to end_with('(terça), às 10h.')
    expect(texto[:detalhe]).to include('Canal: Balcão (WhatsApp do celular)', "Mensagem que o cliente recebe:\nOlá [#{rotulo('cliente.nome')}]")
  end

  describe 'WhatsApp API' do
    let(:caixa) { create_whatsapp_api_inbox(account: conta) }

    it 'aceita o público em texto JSON e ignora um id que a rota não tem', :aggregate_failures do
      pessoa('Ana', '+5511911110001')
      antiga = create_whatsapp_api_campaign(account: conta, user: admin, inbox: caixa, label: etiqueta)
      corpo = { title: 'Nova', inbox_id: caixa.id, message_body: 'Oi', scheduled_at: '2030-12-24T10:00',
                audience: [{ type: 'Label', id: etiqueta.id }].to_json }
      texto = descrever('POST whatsapp_api_campaigns', caminho: { id: antiga.id }, corpo: corpo)

      expect(texto[:frase]).to start_with('Mandar para até 1 pessoa com a etiqueta "vip" no dia 24/12')
      expect(texto[:detalhe]).to include('Campanha: Nova')
      expect(texto.values.join).not_to include(antiga.title)
    end

    it 'cancelar antes da hora diz para quem ela ia, sem falar em cancelar depois', :aggregate_failures do
      agendada = create_whatsapp_api_campaign(account: conta, user: admin, inbox: caixa, label: etiqueta)
      pessoa('Ana', '+5511911110001')

      texto = descrever('POST whatsapp_api_campaigns/:id/cancel', caminho: { id: agendada.id })

      expect(texto[:detalhe]).to include("Campanha: #{agendada.title}", 'Para quem: até 1 pessoa com a etiqueta "vip"')
      expect(texto).to include(frase: 'Mandar a campanha.').and(satisfy { |cartao| cartao.keys.exclude?(:volta) })
    end

    it 'ao retomar, conta também quem parou no meio do envio' do
      parada = create_whatsapp_api_campaign(account: conta, user: admin, inbox: caixa, label: etiqueta)
      { pending: pessoa('Ana', '+5511911110001'), sending: pessoa('Bia', '+5511911110002') }.each do |situacao, contato|
        parada.whatsapp_api_campaign_recipients.create!(account: conta, inbox: caixa, contact: contato, status: situacao)
      end
      parada.update!(status: :paused)

      expect(descrever('POST whatsapp_api_campaigns/:id/resume', caminho: { id: parada.id })[:alcance]).to eq('Vai para até 2 pessoas.')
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
    pessoa('Ana', '+5511911110001')
    detalhe = descrever('POST campaigns', corpo: { title: 'Chegou', inbox_id: canal.inbox.id, template_params: parametros,
                                                   audience: [{ type: 'Label', id: etiqueta.id }] })[:detalhe]

    expect(detalhe).to end_with(<<~TEXTO.chomp)
      Mensagem que o cliente recebe:
      [Foto]
      Oi [#{rotulo('cliente.primeiro_nome')}], chegou!
      Loja Centro
      Botões: Quero, Agora não
    TEXTO
  end

  it 'foto que o modelo pede e ninguém mandou leva a completar', :aggregate_failures do
    partes = [{ 'type' => 'HEADER', 'format' => 'IMAGE' }, { 'type' => 'BODY', 'text' => 'Chegou!' }]
    canal = create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    canal.update!(message_templates: [{ 'name' => 'chegou', 'language' => 'pt_BR', 'status' => 'APPROVED', 'components' => partes }])
    publico = conta.campaign_imports.create!(user: admin, status: :completed, mode: 'single_label', name: 'Clientes', campaign_name: 'Clientes',
                                             channels: { 'whatsapp' => { 'enabled' => true, 'count' => 10 } })
    pessoa('Ana', '+5511911110001')
    pedidos = lambda do |processados|
      dados = { title: 'Chegou', inbox_id: canal.inbox.id, template_params: { name: 'chegou', language: 'pt_BR', processed_params: processados } }
      [descrever('POST campaigns', corpo: dados.merge(audience: [{ type: 'Label', id: etiqueta.id }])),
       descrever('POST campaign_journey/campaigns', corpo: { channel: 'whatsapp_cloud', campaign_import_id: publico.id, campaign: dados })]
    end

    expect(pedidos.call({ body: {} })).to all(include(conserto: include(rotulo: 'Completar a mensagem')))
    com_foto = pedidos.call({ header: { media_url: 'https://loja.test/foto.jpg' } })
    expect(com_foto.flat_map(&:keys)).not_to include(:conserto)
  end

  it 'público com o canal desligado leva a escolher outro', :aggregate_failures do
    caixa = create(:inbox, account: conta, channel: create(:channel_sms, account: conta))
    publico = conta.campaign_imports.create!(user: admin, status: :completed, mode: 'single_label', name: 'Clientes', campaign_name: 'Clientes',
                                             options: { flow: CampaignImport::AUDIENCE_FLOW },
                                             channels: { 'sms' => { 'enabled' => false, 'count' => 100 } })
    corpo = { channel: 'sms', campaign_import_id: publico.id, campaign: { title: 'Natal', inbox_id: caixa.id, message: 'Oi' } }
    texto = descrever('POST campaign_journey/campaigns', corpo: corpo)

    expect(texto[:detalhe]).not_to include('100')
    expect(texto[:conserto]).to include(falta: 'Hoje ninguém receberia esta campanha.', rotulo: 'Dizer quem recebe')
  end

  # As variáveis do público valem no envio por cima das do modelo: o cartão mostra as que saem.
  it 'para um público salvo, mostra as variáveis que saem', :aggregate_failures do
    canal = create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    publico = conta.campaign_imports.create!(user: admin, status: :completed, mode: 'single_label', name: 'Clientes', campaign_name: 'Clientes',
                                             channels: { 'whatsapp' => { 'enabled' => true, 'count' => 1284 } })
    corpo = { channel: 'whatsapp_cloud', campaign_import_id: publico.id,
              campaign: { title: 'Entrega', inbox_id: canal.inbox.id, variable_bindings: { '1' => { source: 'fixed', value: '20' } },
                          template_params: { name: 'sample_shipping_confirmation', language: 'id', processed_params: { body: { '1' => '10' } } } } }
    texto = descrever('POST campaign_journey/campaigns', corpo: corpo)

    expect(texto[:frase]).to eq('Mandar para até 1.284 pessoas do público Clientes agora.')
    expect(texto[:detalhe]).to include('dalam 20 hari kerja')
    expect(texto[:detalhe]).not_to include('dalam 10', 'Para quem')
  end

  it 'lista antiga, sem a conta por canal, diz quantos contatos entraram', :aggregate_failures do
    caixa = create(:inbox, account: conta, channel: create(:channel_sms, account: conta))
    publico = conta.campaign_imports.create!(user: admin, status: :completed, mode: 'single_label', name: 'Clientes', campaign_name: 'Clientes',
                                             imported_contacts_count: 900)
    corpo = { channel: 'sms', campaign_import_id: publico.id, campaign: { title: 'Natal', inbox_id: caixa.id, message: 'Oi' } }
    texto = descrever('POST campaign_journey/campaigns', corpo: corpo)

    expect(texto[:frase]).to eq('Mandar para até 900 pessoas do público Clientes agora.')
  end

  it 'variável do modelo sem ligação com o público leva a completar, mesmo preenchida no modelo' do
    canal = create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    publico = conta.campaign_imports.create!(user: admin, status: :completed, mode: 'single_label', name: 'Clientes', campaign_name: 'Clientes',
                                             channels: { 'whatsapp' => { 'enabled' => true, 'count' => 10 } })
    corpo = { channel: 'whatsapp_cloud', campaign_import_id: publico.id,
              campaign: { title: 'Entrega', inbox_id: canal.inbox.id,
                          template_params: { name: 'sample_shipping_confirmation', language: 'id', processed_params: { body: { '1' => '10' } } } } }

    expect(descrever('POST campaign_journey/campaigns', corpo: corpo)[:conserto]).to include(rotulo: 'Completar a mensagem')
  end

  it 'no WhatsApp Oficial, modelo que não existe leva a completar, mesmo com texto na mensagem' do
    canal = create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    pessoa('Ana', '+5511911110001')
    texto = descrever('POST campaigns', corpo: { title: 'Natal', inbox_id: canal.inbox.id, message: 'Oi',
                                                 audience: [{ type: 'Label', id: etiqueta.id }],
                                                 template_params: { name: 'inventado', language: 'pt_BR' } })

    expect(texto[:conserto]).to include(rotulo: 'Completar a mensagem')
  end

  it 'botão de link sem o endereço leva a completar', :aggregate_failures do
    partes = [{ 'type' => 'BODY', 'text' => 'Seu pedido saiu.' },
              { 'type' => 'BUTTONS', 'buttons' => [{ 'type' => 'URL', 'text' => 'Ver', 'url' => 'https://loja.test/{{1}}' }] }]
    canal = create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    canal.update!(message_templates: [{ 'name' => 'saiu', 'language' => 'pt_BR', 'status' => 'APPROVED', 'components' => partes }])
    pessoa('Ana', '+5511911110001')
    pedir = lambda do |processados|
      descrever('POST campaigns', corpo: { title: 'Saiu', inbox_id: canal.inbox.id, audience: [{ type: 'Label', id: etiqueta.id }],
                                           template_params: { name: 'saiu', language: 'pt_BR', processed_params: processados } })
    end

    expect(pedir.call({})[:conserto]).to include(rotulo: 'Completar a mensagem')
    expect(pedir.call({ buttons: [{ type: 'url', parameter: '10' }] }).keys).not_to include(:conserto)
  end

  it 'campo vazio na mensagem pede para completar, sem derrubar o cartão' do
    caixa = create(:inbox, account: conta, channel: create(:channel_sms, account: conta))
    pessoa('Ana', '+5511911110001')
    texto = descrever('POST campaigns', corpo: { title: 'Oi', inbox_id: caixa.id, message: 'Oi {{.}}',
                                                 audience: [{ type: 'Label', id: etiqueta.id }] })

    expect(texto[:conserto]).to include(rotulo: 'Completar a mensagem')
  end

  describe 'com duas versões' do
    let(:caixa) { create(:inbox, account: conta, channel: create(:channel_sms, account: conta)) }

    def com_publico_de(total, criterio, **escolhas)
      allow(CampaignJourney::RecipientPreview).to receive(:new)
        .and_return(instance_double(CampaignJourney::RecipientPreview, receive_ids: (1..total).to_a))
      publico = conta.campaign_imports.create!(user: admin, status: :completed, mode: 'single_label', name: 'Clientes',
                                               campaign_name: 'Clientes', channels: { 'sms' => { 'enabled' => true, 'count' => total } })
      corpo = { channel: 'sms', campaign_import_id: publico.id,
                campaign: { title: 'Teste', inbox_id: caixa.id, message: '10% hoje',
                            duas_versoes: { criterio: criterio, segunda: { message_body: '20% hoje' } } }.merge(escolhas) }
      descrever('POST campaign_journey/campaigns', corpo: corpo)[:detalhe]
    end

    it 'com muita gente, conta o teste e a escolha' do
      expect(com_publico_de(1284, 'compras')).to end_with(<<~TEXTO.chomp)
        Primeiro, uma parte das pessoas recebe a versão 1 ou a versão 2. Depois de 24 horas, as outras recebem a que teve mais compras.

        Versão 1:
        10% hoje

        Versão 2:
        20% hoje
      TEXTO
    end

    it 'desconta o grupo que não recebe antes de dividir', :aggregate_failures do
      expect(com_publico_de(300, 'respostas')).to include('Depois de 4 horas')
      expect(com_publico_de(300, 'respostas', grupo_de_controle_pct: 10)).to include('Cada pessoa recebe a versão 1 ou a versão 2.')
    end

    it 'com pouca gente, cada pessoa recebe uma' do
      expect(com_publico_de(120, 'respostas')).to include('Cada pessoa recebe a versão 1 ou a versão 2.')
    end

    it 'sem a conta, não promete a segunda etapa' do
      com_publico_de(1284, 'respostas')
      allow(CampaignJourney::RecipientPreview).to receive(:new).and_raise(ActiveRecord::QueryCanceled)
      corpo = { channel: 'sms', campaign_import_id: conta.campaign_imports.last.id,
                campaign: { title: 'Teste', inbox_id: caixa.id, message: '10% hoje', duas_versoes: { segunda: { message_body: '20% hoje' } } } }

      expect(descrever('POST campaign_journey/campaigns', corpo: corpo)[:detalhe]).to include('Cada pessoa recebe a versão 1 ou a versão 2.')
    end
  end

  it 'variável do modelo sem valor aparece como falta, e não como código', :aggregate_failures do
    canal = create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    pessoa('Ana', '+5511911110001')
    corpo = { title: 'Entrega', inbox_id: canal.inbox.id, audience: [{ type: 'Label', id: etiqueta.id }],
              template_params: { name: 'sample_shipping_confirmation', language: 'id', processed_params: { body: { '1' => '' } } } }

    texto = descrever('POST campaigns', corpo: corpo)

    expect(texto[:detalhe]).to include('dalam [falta preencher] hari kerja')
    expect(texto[:conserto]).to include(falta: 'Falta preencher uma parte da mensagem.', rotulo: 'Completar a mensagem')
  end

  it 'campo em formato inesperado não derruba o cartão', :aggregate_failures do
    publico = conta.campaign_imports.create!(user: admin, status: :completed, mode: 'single_label', name: 'Clientes', campaign_name: 'Clientes',
                                             channels: { 'sms' => { 'enabled' => true, 'count' => 5 } })
    corpo = { channel: 'sms', campaign_import_id: publico.id,
              campaign: { title: 'Teste', message: 'Oi', variable_bindings: { '1' => '20' }, template_params: 'x', duas_versoes: { divisao: [50] } } }
    site = create(:inbox, account: conta, channel: create(:channel_widget, account: conta))
    no_site = { title: 'Ajuda', inbox_id: site.id, enabled: true, message: 'Oi', trigger_rules: { time_on_page: { segundos: 10 } } }

    expect(descrever('POST campaign_journey/campaigns', corpo: corpo)[:detalhe]).to end_with("recebe:\nOi")
    expect(descrever('POST campaigns', corpo: no_site)[:detalhe]).to include('Para quem: quem visitar o site')
  end

  it 'ao retomar, mostra o texto de quem conversou há pouco e a etiqueta que fica de fora', :aggregate_failures do
    conta.enable_features!(:campaign_open_window_text)
    canal = create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    publico = conta.campaign_imports.create!(user: admin, status: :completed, mode: 'single_label', name: 'Clientes', campaign_name: 'Clientes',
                                             channels: { 'whatsapp' => { 'enabled' => true, 'count' => 100 } })
    campanha = create(:campaign, account: conta, inbox: canal.inbox, audience: [{ type: 'ExcludeLabel', id: etiqueta.id }],
                                 template_params: { name: 'sample_shipping_confirmation', language: 'id',
                                                    processed_params: { body: { '1' => '3' } } })
    CampaignAudienceLink.create!(account: conta, campaign: campanha, campaign_import: publico)
    CampaignFreeText.create!(account: conta, campaign: campanha, content: 'Oi de novo!')
    detalhe = descrever('PATCH campaigns/:id', caminho: { id: campanha.display_id }, corpo: { title: 'Volta' })[:detalhe]

    expect(detalhe).to include('Para quem: até 100 pessoas do público Clientes, menos quem tem a etiqueta "vip"')
    expect(detalhe).to end_with("Quem conversou com você nas últimas 24 horas recebe:\nOi de novo!")
  end

  it 'ao mudar, só pede para completar o que o pedido mexeu', :aggregate_failures do
    caixa = create(:inbox, account: conta, channel: create(:channel_sms, account: conta))
    campanha = create(:campaign, account: conta, inbox: caixa, audience: [], message: 'Oi {{1}}', scheduled_at: 2.days.from_now)
    mudar = ->(corpo, acao = 'PATCH campaigns/:id') { descrever(acao, caminho: { id: campanha.display_id }, corpo: corpo) }

    expect(mudar.call({ title: 'Volta' }).keys).not_to include(:conserto)
    expect(mudar.call({ title: 'Volta' }, 'PUT campaigns/:id').keys).not_to include(:conserto)
    expect(mudar.call({ audience: [] })[:conserto]).to include(rotulo: 'Dizer quem recebe')
    expect(mudar.call({ message: 'Até {{1}}' })[:conserto]).to include(rotulo: 'Completar a mensagem')
    expect(mudar.call({ message: 'Até sexta' }).keys).not_to include(:conserto)
  end

  describe 'campanha que já existe' do
    # O `:id` do e-mail é o de email_campaigns: antes, o cartão procurava em campaigns e podia dizer o nome de outra.
    let(:email) { create(:email_campaign, account: conta, name: 'Boletim', subject: 'Novidades para {{ nome }}', body_html: corpo) }
    let(:corpo) do
      '<html><head><title>x</title><style>p{}</style></head><body><p>Oi <b>{{ primeiro_nome }}</b>!</p><p>Frete grátis até sexta.</p>' \
        '<div class="footer-locked"><a href="{{ unsubscribe_url }}">Descadastrar</a></div></body></html>'
    end

    before { create_list(:email_campaign_recipient, 2, email_campaign: email) }

    it 'mandar o e-mail agora diz o assunto e, uma vez só, quantas pessoas', :aggregate_failures do
      create(:campaign, account: conta, id: email.id, title: 'Outra campanha')
      texto = descrever('POST email_campaigns/campaigns/:id/send_now', caminho: { id: email.id })

      expect(texto[:frase]).to eq('Mandar para até 2 pessoas agora.')
      expect(texto[:detalhe]).to eq(<<~TEXTO.chomp)
        Campanha: Boletim
        Canal: E-mail (sender@example.org)

        Assunto:
        Novidades para [#{rotulo('cliente.nome')}]

        Começo do e-mail:
        Oi [#{rotulo('cliente.primeiro_nome')}]!
        Frete grátis até sexta.
      TEXTO
      expect(texto[:mensagens].pluck(:titulo)).to eq(['Assunto', 'Começo do e-mail'])
    end

    it 'e-mail agendado diz o dia e que dá para cancelar', :aggregate_failures do
      texto = descrever('POST email_campaigns/campaigns/:id/schedule', caminho: { id: email.id }, corpo: { scheduled_at: '2030-12-26T12:00:00Z' })

      expect(texto[:frase]).to end_with('(quinta), às 9h.')
      expect(texto[:volta]).to eq('Dá para cancelar até a hora do envio.')
    end

    it 'e-mail sem ninguém não oferece deixar marcado, porque a plataforma recusa', :aggregate_failures do
      email.email_campaign_recipients.destroy_all
      conserto = descrever('POST email_campaigns/campaigns/:id/schedule', caminho: { id: email.id },
                                                                          corpo: { scheduled_at: '2030-12-26T12:00:00Z' })[:conserto]

      expect(conserto).to include(rotulo: 'Dizer quem recebe')
      expect(conserto.keys).not_to include(:mesmo_assim)
    end

    it 'e-mail com a conta que falha não vira ninguém', :aggregate_failures do
      allow(CampaignJourney::EmailAudienceRecipients).to receive(:new).and_raise(ActiveRecord::QueryCanceled)
      texto = descrever('POST email_campaigns/campaigns/:id/send_now', caminho: { id: email.id })

      expect(texto[:frase]).to eq('Mandar para as pessoas da lista desta campanha agora.')
      expect(texto[:detalhe]).to include('Para quem: as pessoas da lista desta campanha (não deu para contar agora)')
      expect(texto.keys).not_to include(:conserto)
    end

    it 'ao retomar, conta só quem ainda não recebeu' do
      email.email_campaign_recipients.first.update!(status: :sent, sent_at: Time.current)

      expect(descrever('POST email_campaigns/campaigns/:id/resume', caminho: { id: email.id })[:detalhe])
        .to include('Para quem: até 1 pessoa que ainda não recebeu')
    end

    it 'e-mail sem assunto leva a completar em vez de falhar no toque' do
      email.update!(subject: '')

      expect(descrever('POST email_campaigns/campaigns/:id/send_now', caminho: { id: email.id })[:conserto])
        .to include(rotulo: 'Completar a mensagem')
    end

    it 'apagar não diz quando sai nem para quantas pessoas vai', :aggregate_failures do
      texto = descrever('DELETE email_campaigns/campaigns/:id', caminho: { id: email.id })

      expect(texto[:detalhe]).to include('Campanha: Boletim').and(satisfy { |detalhe| detalhe.exclude?('Quando:') })
      expect(texto.keys).not_to include(:alcance)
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
