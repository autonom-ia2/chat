require 'rails_helper'

# #4085: a pessoa lê "às 10h", sai para um café e toca em "Sim" às 10h20. A plataforma aceita hora passada e manda na
# hora: aqui nada sai, e o cartão pergunta de novo.
RSpec.describe 'Guia da Plataforma — campanha confirmada depois da hora marcada', type: :request do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:etiqueta) { conta.labels.create!(title: 'vip') }
  let(:sms) { create(:inbox, account: conta, name: 'Vendas', channel: create(:channel_sms, account: conta)) }
  let(:dez_horas) { Time.zone.parse('2030-12-24T13:00:00Z') }
  let(:conversa) { Autonomia::Guide::Conversa.create!(account: conta, user: admin, titulo: 'manda a campanha') }
  let(:sem_cancelar) { 'A hora marcada já passou. Mando agora ou você escolhe outra hora? Se mandar agora, não dá mais para cancelar.' }

  before do
    allow(Autonomia::Guide::Seed).to receive(:eligible?).and_return(true)
    conta.update!(reporting_timezone: 'America/Sao_Paulo', locale: 'pt_BR')
    create_labelled_contact(account: conta, label: etiqueta, name: 'Ana', phone_number: '+5511911110001')
    travel_to(dez_horas - 10.minutes)
  end

  # O cartão como o Guia o propõe, às 9h50.
  def propor(acao, corpo: {}, caminho: nil)
    dados = { descricao: 'Mandar a campanha.', caminho: caminho, corpo: corpo }.compact
    descricao = I18n.with_locale(:pt_BR) { Autonomia::Guide::Acoes.new(account: conta, user: admin).descrever(acao, dados) }
    turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'manda', tela: 'home')
    turno.update!(status: 'done', acao: { nome: acao, dados: dados, descricao: descricao })
    turno.reload
  end

  def tocar(turno, repeticao: false, **extra)
    post "/api/v1/accounts/#{conta.id}/autonomia/guide/acoes/#{repeticao ? 'repetir' : 'executar'}",
         params: { acao: turno.acao['nome'], dados: turno.acao['dados'], pedido_id: turno.pedido_id, **extra },
         headers: admin.create_new_auth_token, as: :json
    response.parsed_body
  end

  def da_caixa(**extra)
    { title: 'Natal', inbox_id: sms.id, message: 'Oi', audience: [{ type: 'Label', id: etiqueta.id }], scheduled_at: dez_horas.iso8601 }.merge(extra)
  end

  # O que chega à plataforma, sem depender do motor de cada canal.
  def anotar_os_pedidos
    pedidos = []
    plataforma = instance_double(Autonomia::Guide::Acoes, desfazivel?: false)
    allow(plataforma).to receive(:executar) do |_acao, dados|
      pedidos << dados[:corpo]
      Autonomia::Guide::Acoes::Resultado.new(ok: true, mensagem: 'Pronto, feito.')
    end
    allow(Autonomia::Guide::Acoes).to receive(:new).and_return(plataforma)
    pedidos
  end

  it 'antes da hora, o toque agenda como sempre', :aggregate_failures do
    turno = propor('POST campaigns', corpo: da_caixa)

    expect(tocar(turno)).to include('mensagem' => a_string_including('está marcada para 24/12'), 'execucao' => include('campanha'))
    expect(conta.campaigns.sole.scheduled_at).to eq(dez_horas)
    expect(turno.reload.acao['descricao']).not_to have_key('conserto')
  end

  it 'depois da hora, nada sai: o cartão oferece outra hora ou agora', :aggregate_failures do
    turno = propor('POST campaigns', corpo: da_caixa)
    travel_to(dez_horas + 20.minutes)

    corpo = tocar(turno)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(corpo).to include('acao_estado' => 'hora_passou', 'error' => sem_cancelar)
    expect(corpo.dig('descricao', 'conserto')).to include('rotulo' => 'Escolher outra hora', 'mesmo_assim' => 'Mandar agora', 'agora' => true,
                                                          'nao' => 'Não mandar',
                                                          'sem_a_frase' => 'A hora marcada já passou. Se mandar agora, vai para até 1 pessoa ' \
                                                                           'com a etiqueta "vip" e não dá mais para cancelar.',
                                                          'pedido' => 'Quero escolher outra hora para a campanha "Natal", que vai para ' \
                                                                      'até 1 pessoa com a etiqueta "vip".')
    expect(conta.campaigns.count).to eq(0)
    # A conversa reaberta mostra a mesma pergunta, e a tela que repete sozinha também não manda.
    expect(turno.reload).to have_attributes(acao_estado: nil, acao: include('descricao' => corpo['descricao']))
    expect(tocar(turno, repeticao: true)).to include('acao_estado' => 'hora_passou')
    expect(conta.campaigns.count).to eq(0)
  end

  it '"Mandar agora" manda uma vez só, com a hora de agora, e o cartão deixa de falar na hora velha', :aggregate_failures do
    turno = propor('POST campaigns', corpo: da_caixa)
    travel_to(dez_horas + 20.minutes)
    tocar(turno)

    expect(tocar(turno, agora: true)).to include('mensagem' => 'Pronto. A campanha começa a sair em até 5 minutos.',
                                                 'descricao' => include('frase' => 'Mandar para até 1 pessoa com a etiqueta "vip" agora.'))
    expect(conta.campaigns.sole.scheduled_at).to eq(Time.current)

    tocar(turno, agora: true)
    tocar(turno, agora: true, repeticao: true)
    tocar(turno)
    expect(conta.campaigns.count).to eq(1)
    expect(turno.reload.acao['descricao'].keys).not_to include('conserto', 'volta')
  end

  # #4083 — o servidor cai depois de a plataforma gravar a campanha e antes de alguém anotar o desfecho.
  describe 'o servidor cai depois de "Mandar agora"' do
    # O corte do rack-timeout não é StandardError: passa por todo `rescue` comum.
    let(:queda) { Class.new(Exception) } # rubocop:disable Lint/InheritException
    let(:em_5_minutos) { 'Pronto. A campanha começa a sair em até 5 minutos.' }

    def mandar_e_cair(turno)
      chamadas = 0
      allow_any_instance_of(Autonomia::Guide::AcaoConfirmada).to receive(:registrar).and_wrap_original do |original, *args| # rubocop:disable RSpec/AnyInstance
        chamadas += 1
        raise queda, 'corte dos 15s' if chamadas == 1

        original.call(*args)
      end
      travel_to(dez_horas + 20.minutes)
      tocar(turno, agora: true)
      expect(turno.reload.acao_estado).to eq('comecou')
    end

    it 'quem conclui acha a campanha, diz quando ela sai e não manda outra', :aggregate_failures do
      turno = propor('POST campaigns', corpo: da_caixa)
      mandar_e_cair(turno)
      travel 40.seconds

      expect(tocar(turno, repeticao: true)).to include('mensagem' => em_5_minutos,
                                                       'descricao' => include('frase' => 'Mandar para até 1 pessoa com a etiqueta "vip" agora.'))
      tocar(turno, agora: true)
      expect(conta.campaigns.sole.scheduled_at).to eq(dez_horas + 20.minutes)
      expect(turno.reload).to have_attributes(acao_estado: 'feita', acao_resultado: em_5_minutos)
    end

    it 'quem volta horas depois lê que foi feito, e não que ainda vai sair', :aggregate_failures do
      turno = propor('POST campaigns', corpo: da_caixa)
      mandar_e_cair(turno)
      travel 5.hours

      expect(tocar(turno, repeticao: true)).to include('mensagem' => I18n.t('autonomia.guide.done', locale: :pt_BR))
      expect(conta.campaigns.count).to eq(1)
    end

    it 'vale ao mudar a hora de uma campanha que já existe', :aggregate_failures do
      campanha = create(:campaign, account: conta, inbox: sms, title: 'Natal', audience: [{ type: 'Label', id: etiqueta.id }],
                                   scheduled_at: dez_horas + 2.days)
      turno = propor('PATCH campaigns/:id', caminho: { id: campanha.display_id }, corpo: { scheduled_at: dez_horas.iso8601 })
      mandar_e_cair(turno)
      travel 40.seconds

      expect(tocar(turno, repeticao: true)).to include('mensagem' => em_5_minutos)
      expect(campanha.reload.scheduled_at).to eq(dez_horas + 20.minutes)
    end

    it 'a de mesmo nome em outra caixa não conta como esta' do
      turno = propor('POST campaigns', corpo: da_caixa)
      mandar_e_cair(turno)
      conta.campaigns.sole.update!(inbox: create(:inbox, account: conta, channel: create(:channel_sms, account: conta)))

      expect(tocar(turno, repeticao: true)).to include('acao_estado' => 'sem_certeza')
    end

    it 'a que alguém já cancelou, ou que falhou, não é anunciada', :aggregate_failures do
      caixa = create_whatsapp_api_inbox(account: conta)
      turno = propor('POST whatsapp_api_campaigns', corpo: { title: 'Volta', inbox_id: caixa.id, message_body: 'Oi',
                                                             scheduled_at: dez_horas.iso8601, audience: [{ type: 'Label', id: etiqueta.id }] })
      travel_to(dez_horas + 20.minutes)
      gravada = create_whatsapp_api_campaign(account: conta, user: admin, inbox: caixa, label: etiqueta)
      gravada.update!(title: 'Volta', scheduled_at: Time.current)
      hora = Autonomia::Guide::CartaoDaCampanha::HoraMarcada
      acao = hora.new(turno.acao).como_agora(Time.current.iso8601)

      expect(hora.new(acao).gravada?(conta)).to be(true)
      %i[cancelled failed].each do |fim|
        gravada.update!(status: fim)
        expect(hora.new(acao).gravada?(conta)).to be(false)
      end
    end

    it 'vale para o e-mail agendado, e não para o que já foi cancelado', :aggregate_failures do
      email = create(:email_campaign, account: conta, name: 'Boletim', subject: 'Novidades', body_html: '<p>Oi</p>')
      create(:email_campaign_recipient, email_campaign: email)
      turno = propor('POST email_campaigns/campaigns/:id/schedule', caminho: { id: email.id }, corpo: { scheduled_at: dez_horas.iso8601 })
      agora = (dez_horas + 20.minutes).iso8601
      hora = Autonomia::Guide::CartaoDaCampanha::HoraMarcada.new(
        Autonomia::Guide::CartaoDaCampanha::HoraMarcada.new(turno.acao).como_agora(agora)
      )

      expect(hora.gravada?(conta)).to be(false)
      email.update_columns(status: 1, scheduled_at: agora) # rubocop:disable Rails/SkipsModelValidations
      expect(hora.gravada?(conta)).to be(true)
      email.update_columns(status: 5) # rubocop:disable Rails/SkipsModelValidations
      expect(hora.gravada?(conta)).to be(false)
    end

    it 'sem achar a campanha, não diz que foi nem manda de novo', :aggregate_failures do
      turno = propor('POST campaigns', corpo: da_caixa)
      mandar_e_cair(turno)
      conta.campaigns.destroy_all

      expect(tocar(turno, repeticao: true)).to include('acao_estado' => 'sem_certeza')
      expect(tocar(turno, agora: true)).to include('acao_estado' => 'sem_certeza')
      expect(conta.campaigns.count).to eq(0)
    end

    it 'e cai de novo no meio do envio: cada pessoa recebe no máximo uma', :aggregate_failures do
      create_labelled_contact(account: conta, label: etiqueta, name: 'Bia', phone_number: '+5511911110002')
      turno = propor('POST campaigns', corpo: da_caixa)
      mandar_e_cair(turno)
      2.times { tocar(turno, repeticao: true) }
      recebidas = []
      allow_any_instance_of(Channel::Sms).to receive(:send_text_message) do |_canal, telefone, _texto| # rubocop:disable RSpec/AnyInstance
        recebidas << telefone
        raise queda, 'deploy'
      end

      expect { conta.campaigns.sole.trigger! }.to raise_error(queda)
      Campaign.find(conta.campaigns.sole.id).trigger!

      expect(recebidas.size).to eq(1)
    end
  end

  describe 'com horário de envio na conta, das 8h às 11h' do
    let(:em_5_minutos) { 'Pronto. A campanha começa a sair em até 5 minutos.' }
    let(:quando_abrir) { 'Pronto. A campanha começa a sair quando abrir o horário de envio da sua conta.' }

    before do
      horario = { 'inicio' => 8, 'fim' => 11, 'dias_da_semana' => (0..6).to_a }
      conta.update!(settings: conta.settings.to_h.merge('ritmo_de_envio' => { 'horario' => horario }))
    end

    def fim_do_email(quando)
      email = create(:email_campaign, account: conta, name: 'Boletim', subject: 'Novidades', body_html: '<p>Oi</p>')
      create(:email_campaign_recipient, email_campaign: email)
      turno = propor('POST email_campaigns/campaigns/:id/schedule', caminho: { id: email.id }, corpo: { scheduled_at: dez_horas.iso8601 })
      anotar_os_pedidos
      travel_to(quando)
      tocar(turno, agora: true)['mensagem']
    end

    it 'dentro do horário, sai em até 5 minutos' do
      expect(fim_do_email(dez_horas + 20.minutes)).to eq(em_5_minutos)
    end

    it 'às 10h58 o próximo disparo já cai fora: espera abrir' do
      expect(fim_do_email(dez_horas + 58.minutes)).to eq(quando_abrir)
    end

    it 'a campanha por etiqueta não espera o horário' do
      turno = propor('POST campaigns', corpo: da_caixa)
      travel_to(dez_horas + 3.hours)

      expect(tocar(turno, agora: true)['mensagem']).to eq(em_5_minutos)
    end
  end

  it 'depois de um "Não", o toque tarde também pergunta, e "Mandar agora" vale mesmo repetido pela tela', :aggregate_failures do
    turno = propor('POST campaigns', corpo: da_caixa)
    turno.update!(acao_estado: 'cancelada')
    travel_to(dez_horas + 20.minutes)

    expect(tocar(turno)).to include('acao_estado' => 'hora_passou')
    tocar(turno, agora: true, repeticao: true)

    expect(conta.campaigns.count).to eq(1)
  end

  it 'campanha sem hora sai com o toque, a qualquer hora', :aggregate_failures do
    turno = propor('POST campaigns', corpo: da_caixa.except(:scheduled_at))
    travel_to(dez_horas + 20.minutes)

    expect(tocar(turno)).to include('mensagem' => I18n.t('autonomia.guide.done', locale: :pt_BR))
    expect(conta.campaigns.count).to eq(1)
  end

  it 'o cartão que já dizia "agora", por hora passada, segue como está' do
    turno = propor('POST campaigns', corpo: da_caixa(scheduled_at: (dez_horas - 1.day).iso8601))
    travel_to(dez_horas + 20.minutes)
    tocar(turno)

    expect(conta.campaigns.count).to eq(1)
  end

  it 'vale para o WhatsApp do celular, na hora da conta, e lá ainda dá para parar no meio', :aggregate_failures do
    caixa = create_whatsapp_api_inbox(account: conta)
    turno = propor('POST whatsapp_api_campaigns', corpo: { title: 'Volta', inbox_id: caixa.id, message_body: 'Oi', scheduled_at: '2030-12-24T10:00',
                                                           audience: [{ type: 'Label', id: etiqueta.id }] })
    pedidos = anotar_os_pedidos
    travel_to(dez_horas + 1.minute)

    expect(tocar(turno)['error']).to end_with('Se mandar agora, só dá para cancelar para quem ainda não recebeu.')
    expect(pedidos).to be_empty
    tocar(turno, agora: true)
    expect(pedidos).to contain_exactly(include(scheduled_at: Time.current.iso8601))
  end

  it 'vale para o público salvo, com a hora dentro do envelope', :aggregate_failures do
    publico = conta.campaign_imports.create!(user: admin, status: :completed, mode: 'single_label', name: 'Clientes', campaign_name: 'Clientes',
                                             channels: { 'sms' => { 'enabled' => true, 'count' => 5 } })
    turno = propor('POST campaign_journey/campaigns',
                   corpo: { channel: 'sms', campaign_import_id: publico.id,
                            campaign: { title: 'Natal', inbox_id: sms.id, message: 'Oi', scheduled_at: dez_horas.iso8601 } })
    pedidos = anotar_os_pedidos
    travel_to(dez_horas + 20.minutes)

    expect(tocar(turno)['error']).to eq(sem_cancelar)
    expect(pedidos).to be_empty
    tocar(turno, agora: true)
    expect(pedidos).to contain_exactly(include(campaign: include(title: 'Natal', scheduled_at: Time.current.iso8601)))
  end

  it 'vale para o e-mail agendado', :aggregate_failures do
    email = create(:email_campaign, account: conta, name: 'Boletim', subject: 'Novidades', body_html: '<p>Oi</p>')
    create(:email_campaign_recipient, email_campaign: email)
    turno = propor('POST email_campaigns/campaigns/:id/schedule', caminho: { id: email.id }, corpo: { scheduled_at: dez_horas.iso8601 })
    pedidos = anotar_os_pedidos
    travel_to(dez_horas + 20.minutes)

    expect(tocar(turno)).to include('acao_estado' => 'hora_passou')
    expect(pedidos).to be_empty
    tocar(turno, agora: true)
    expect(pedidos).to contain_exactly({ scheduled_at: Time.current.iso8601 })
  end

  %w[PATCH PUT].each do |verbo|
    it "vale para mudar a hora de uma campanha (#{verbo}), e mudar só o nome não pergunta", :aggregate_failures do
      campanha = create(:campaign, account: conta, inbox: sms, title: 'Natal', audience: [{ type: 'Label', id: etiqueta.id }],
                                   scheduled_at: dez_horas + 2.days)
      muda = ->(corpo) { propor("#{verbo} campaigns/:id", caminho: { id: campanha.display_id }, corpo: corpo) }
      hora = muda.call({ scheduled_at: dez_horas.iso8601 })
      nome = muda.call({ title: 'Natal 2' })
      travel_to(dez_horas + 20.minutes)

      # O "Não" ali deixa a campanha na hora em que já estava: o botão não diz "Não mandar".
      conserto = tocar(hora).dig('descricao', 'conserto')
      expect(conserto).to include('agora' => true)
      expect(conserto).not_to have_key('nao')
      expect(campanha.reload.scheduled_at).to eq(dez_horas + 2.days)
      descricao = tocar(hora, agora: true)['descricao']
      expect(campanha.reload.scheduled_at).to eq(Time.current)
      expect(descricao).to include('frase' => 'Mandar para até 1 pessoa com a etiqueta "vip" agora.', 'campanha' => 'Natal')
      expect(descricao['detalhe']).not_to include('Quando')

      tocar(nome)
      expect(campanha.reload.title).to eq('Natal 2')
    end
  end
end
