require 'rails_helper'

# #4085: o Guia monta a campanha e às vezes não diz o canal, ou diz um que não é o da caixa. O servidor resolve, e o cartão
# só diz "ninguém" quando contou no canal certo e deu zero.
RSpec.describe Autonomia::Guide::CartaoDaCampanha::CaixaDoPedido do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:operador) { Autonomia::Guide::Contexto.new(account: conta, user: admin) }
  let(:oficial) do
    canal = create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    canal.inbox.tap { |caixa| caixa.update!(name: 'Vendas') }
  end
  let(:publico) { publico_com({ 'whatsapp' => { 'enabled' => true, 'count' => 1 } }) }
  let(:campanha) do
    { title: 'Entrega', template_params: { name: 'sample_shipping_confirmation', language: 'id' },
      variable_bindings: { '1' => { source: 'fixed', value: '3' } } }
  end

  before { conta.enable_features!('whatsapp_campaign') }

  def publico_com(canais, status: :completed)
    conta.campaign_imports.create!(user: admin, status: status, mode: 'single_label', name: 'Clientes', campaign_name: 'Clientes',
                                   options: { flow: CampaignImport::AUDIENCE_FLOW }, channels: canais)
  end

  def propor(corpo, acao: 'POST campaign_journey/campaigns')
    I18n.with_locale(:pt_BR) do
      Autonomia::Agents::Tools::Native::GuiaAcao.new(
        agent: nil, params: { 'acao' => acao, 'descricao' => 'Mandar.', 'corpo_json' => corpo.to_json }, operador: operador
      ).call
      operador.proposta
    end
  end

  def caixa_de_sms = create(:channel_sms, account: conta).inbox

  it 'sem canal, usa o da caixa escolhida e conta a pessoa que está no público', :aggregate_failures do
    proposta = propor({ campaign_import_id: publico.id, campaign: campanha.merge(inbox_id: oficial.id) })

    expect(proposta[:descricao][:frase]).to eq('Mandar para até 1 pessoa agora.')
    expect(proposta[:descricao][:detalhe]).to include('Canal: Vendas (WhatsApp oficial)')
    expect(proposta[:descricao]).not_to include(:conserto)
    expect(proposta[:dados][:corpo]).to include(channel: 'whatsapp_cloud')
  end

  # O caso visto no ar: uma pessoa no público, e o cartão dizia "ninguém" e tirava o botão de mandar.
  %w[sms whatsapp whatsapp_api email inventado].each do |canal|
    it "canal que não combina com a caixa (#{canal}) vira o da caixa", :aggregate_failures do
      proposta = propor({ channel: canal, campaign_import_id: publico.id, campaign: campanha.merge(inbox_id: oficial.id) })

      expect(proposta[:dados][:corpo]).to include(channel: 'whatsapp_cloud')
      expect(proposta[:descricao][:frase]).to eq('Mandar para até 1 pessoa agora.')
      expect(proposta[:descricao]).not_to include(:conserto)
    end
  end

  it 'canal ligado sem a conta gravada não vira ninguém', :aggregate_failures do
    oficial
    sem_conta = publico_com({ 'whatsapp' => { 'enabled' => true } })
    descricao = propor({ campaign_import_id: sem_conta.id, campaign: campanha })[:descricao]

    expect(descricao[:detalhe]).to include('Para quem: Clientes')
    expect(descricao).not_to include(:conserto)
  end

  it 'canal e público dentro da campanha vão para onde a plataforma lê', :aggregate_failures do
    de_fora = { channel: 'whatsapp_cloud', campaign_import_id: publico.id, draft_id: 5 }
    corpo = propor({ campaign: campanha.merge(inbox_id: oficial.id, **de_fora) })[:dados][:corpo]

    expect(corpo).to include(de_fora)
    expect(corpo[:campaign].keys).not_to include(*de_fora.keys)
  end

  it 'sem caixa, usa a única que serve, sem perguntar', :aggregate_failures do
    oficial
    caixa_de_sms # não serve: o pedido traz um modelo do WhatsApp Oficial
    proposta = propor({ campaign_import_id: publico.id, campaign: campanha })

    expect(proposta[:dados][:corpo]).to include(channel: 'whatsapp_cloud', campaign: include(inbox_id: oficial.id))
    expect(proposta[:descricao]).not_to include(:conserto)
  end

  it 'o modelo aprovado vale mais que o canal escrito errado' do
    oficial
    proposta = propor({ channel: 'sms', campaign_import_id: publico.id, campaign: campanha })

    expect(proposta[:dados][:corpo]).to include(channel: 'whatsapp_cloud', campaign: include(inbox_id: oficial.id))
  end

  it 'com duas que servem, pede o número e não fala em ninguém', :aggregate_failures do
    oficial
    caixa_de_sms
    nos_dois = publico_com({ 'whatsapp' => { 'enabled' => true, 'count' => 1 }, 'sms' => { 'enabled' => true, 'count' => 1 } })
    descricao = propor({ campaign_import_id: nos_dois.id, campaign: { title: 'Natal', message: 'Oi' } })[:descricao]

    expect(descricao[:conserto]).to include(falta: 'De qual número a campanha sai?')
    expect(descricao[:conserto][:opcoes]).to include({ rotulo: 'Vendas', pedido: 'Quero que esta campanha saia pelo número Vendas.' })
    expect(descricao[:conserto][:opcoes].size).to eq(2)
    expect(descricao[:detalhe]).to include('Para quem: Clientes')
    expect(descricao.values.join).not_to include('ninguém')
  end

  it 'caixa que não manda campanha pede outra, em vez de trocar calada', :aggregate_failures do
    oficial
    site = create(:inbox, account: conta, channel: create(:channel_widget, account: conta))
    proposta = propor({ campaign_import_id: publico.id, campaign: campanha.merge(inbox_id: site.id) })

    expect(proposta[:descricao][:conserto][:opcoes].pluck(:rotulo)).to eq(['Vendas'])
    expect(proposta[:dados][:corpo][:campaign]).to include(inbox_id: site.id)
  end

  it 'só vale o número por onde o público recebe, sem perguntar' do
    oficial
    caixa_de_sms
    corpo = propor({ campaign_import_id: publico.id, campaign: { title: 'Natal', message: 'Oi' } })[:dados][:corpo]

    expect(corpo).to include(channel: 'whatsapp_cloud', campaign: include(inbox_id: oficial.id))
  end

  it 'quem não vê uma caixa não a recebe como escolha' do
    outra = create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
    pessoa = create(:user, account: conta, role: :agent)
    create(:inbox_member, user: pessoa, inbox: oficial)
    pedido = { campaign_import_id: publico.id }
    vistas = [pessoa, admin].map do |quem|
      described_class.new(conta, 'POST campaign_journey/campaigns', conta.account_users.find_by(user: quem)).servem(pedido)
    end

    expect(vistas).to match([[oficial], contain_exactly(oficial, outra)])
  end

  it 'e-mail sem assunto continua sendo e-mail' do
    caixa_de_sms
    corpo = propor({ channel: 'email', campaign_import_id: publico.id, campaign: { title: 'Boletim' } })[:dados][:corpo]

    expect(corpo).to eq(channel: 'email', campaign_import_id: publico.id, campaign: { title: 'Boletim' })
  end

  it 'sem assunto, a caixa escolhida vale mais que o canal de e-mail' do
    sms = caixa_de_sms
    campanha_dela = { title: 'Natal', message: 'Oi', inbox_id: sms.id }
    corpo = propor({ channel: 'email', campaign_import_id: publico.id, campaign: campanha_dela })[:dados][:corpo]

    expect(corpo).to include(channel: 'sms', campaign: include(inbox_id: sms.id))
  end

  it 'público que não recebe por nenhum número pergunta quem recebe, e não o número', :aggregate_failures do
    oficial # sem modelo, também falta a mensagem: antes dela vem quem recebe
    caixa_de_sms
    simples = { title: 'Natal', message: 'Oi' }
    no_site = simples.merge(inbox_id: create(:inbox, account: conta).id)
    so_email = publico_com({ 'email' => { 'enabled' => true, 'count' => 4 } })
    consertos = [simples, no_site].map { |dela| propor({ campaign_import_id: so_email.id, campaign: dela })[:descricao][:conserto] }

    expect(consertos).to all(include(falta: 'Hoje ninguém receberia esta campanha.', rotulo: 'Dizer quem recebe'))
  end

  it 'sem número na conta, público só de e-mail pergunta quem recebe antes de conectar' do
    so_email = publico_com({ 'email' => { 'enabled' => true, 'count' => 4 } })

    expect(propor({ campaign_import_id: so_email.id, campaign: campanha })[:descricao][:conserto]).to include(rotulo: 'Dizer quem recebe')
  end

  it 'com as campanhas do WhatsApp desligadas na conta, diz isso, e não que ninguém receberia' do
    oficial
    conta.disable_features!('whatsapp_campaign')
    descricao = propor({ campaign_import_id: publico.id, campaign: campanha })[:descricao]

    expect(descricao[:conserto]).to include(rotulo: 'Ver como pedir')
  end

  it 'com um número só, que o público não recebe, não pede para conectar outro' do
    caixa_de_sms
    descricao = propor({ campaign_import_id: publico.id, campaign: { title: 'Natal', message: 'Oi' } })[:descricao]

    expect(descricao[:conserto]).to include(rotulo: 'Dizer quem recebe')
  end

  it 'quem não vê o número que alcança o público é levado a pedir acesso, mesmo vendo outro' do
    oficial
    pessoa = create(:user, account: conta, role: :agent)
    create(:inbox_member, user: pessoa, inbox: caixa_de_sms)
    leitura = Autonomia::Guide::CartaoDaCampanha::DaJornada.new(
      account: conta, acao: 'POST campaign_journey/campaigns', id: nil, valores: { 'campaign_import_id' => publico.id }
    )
    conserto = I18n.with_locale(:pt_BR) { leitura.conserto_da_caixa(conta.account_users.find_by(user: pessoa)) }

    expect(conserto).to include(falta: 'Você ainda não tem acesso ao número que manda campanhas.', rotulo: 'Ver quem pode liberar')
  end

  it 'sem nenhum número que sirva, leva a conectar um' do
    descricao = propor({ campaign_import_id: publico.id, campaign: campanha })[:descricao]

    expect(descricao[:conserto]).to include(falta: 'Falta conectar um número que mande campanhas.', rotulo: 'Conectar um número')
  end

  it 'público vazio de verdade diz que ninguém receberia', :aggregate_failures do
    vazio = publico_com({ 'whatsapp' => { 'enabled' => true, 'count' => 0 } })
    descricao = propor({ campaign_import_id: vazio.id, campaign: campanha.merge(inbox_id: oficial.id) })[:descricao]

    expect(descricao[:detalhe]).to include('Para quem: ninguém do público Clientes por enquanto')
    expect(descricao[:conserto]).to include(falta: 'Hoje ninguém receberia esta campanha.')
  end

  it 'público que ainda está sendo salvo não vira "ninguém"' do
    salvando = publico_com({}, status: :importing)
    descricao = propor({ campaign_import_id: salvando.id, campaign: campanha.merge(inbox_id: oficial.id) })[:descricao]

    expect(descricao.values.join).not_to include('ninguém')
  end

  it 'o rascunho de e-mail segue como veio', :aggregate_failures do
    oficial
    por_email = publico_com({ 'email' => { 'enabled' => true, 'count' => 4 } })
    proposta = propor({ channel: 'email', campaign_import_id: por_email.id, campaign: { title: 'Boletim', subject: 'Novidades' } })

    expect(proposta[:dados][:corpo]).to eq(channel: 'email', campaign_import_id: por_email.id, campaign: { title: 'Boletim', subject: 'Novidades' })
    expect(proposta[:descricao]).not_to include(:conserto)
  end

  it 'com assunto é e-mail, e não sai pelo WhatsApp, mesmo com uma caixa dele junto' do
    [{ campaign: {} }, { channel: 'email', campaign: { inbox_id: oficial.id } }].each do |jeito|
      corpo = jeito.deep_merge(campaign_import_id: publico.id, campaign: { title: 'Boletim', subject: 'Novidades' })
      completo = described_class.new(conta, 'POST campaign_journey/campaigns', operador.account_user).completar({ corpo: corpo })

      expect(completo[:corpo]).to eq(corpo.merge(channel: 'email', campaign: corpo[:campaign].except(:inbox_id)))
    end
  end

  it 'por etiqueta, sem caixa, também usa a única que serve', :aggregate_failures do
    sms = caixa_de_sms
    vip = conta.labels.create!(title: 'vip')
    create_labelled_contact(account: conta, label: vip, name: 'Ana', phone_number: '+5511911110001')
    proposta = propor({ title: 'Natal', message: 'Oi', audience: [{ type: 'Label', id: vip.id }] }, acao: 'POST campaigns')

    expect(proposta[:dados][:corpo]).to include(inbox_id: sms.id)
    expect(proposta[:descricao][:frase]).to eq('Mandar para até 1 pessoa agora.')
  end
end
