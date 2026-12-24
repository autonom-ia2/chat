require 'rails_helper'

# #4143: o lembrete da renovação ao cliente em "Ajustar renovações": ligar em um toque, o que a tela lê e quem é avisado de
# que falta autorizar o custo. Tudo fictício; a Meta é falsa.
RSpec.describe 'Carteira de seguros: lembrete da renovação ao cliente', type: :request do
  let(:account) { conta_com_carteira(name: 'Corretora Exemplo', reporting_timezone: 'America/Sao_Paulo', locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:caminho) { "/api/v1/accounts/#{account.id}/relacionamentos/seguros/renovacoes" }

  around { |example| with_modified_env(CRM_KANBAN_ENABLED: 'true') { example.run } }

  before do
    travel_to(Time.utc(2026, 11, 12, 15))
    account.enable_features!('whatsapp_templates_journey')
  end

  def ler(quem: admin)
    get caminho, headers: quem.create_new_auth_token
    response.parsed_body['aviso']
  end

  def guardar(dados, quem: admin)
    put caminho, params: dados, headers: quem.create_new_auth_token, as: :json
    response.parsed_body['aviso']
  end

  def config
    Carteira::RenovacaoConfig.find_by(account_id: account.id)
  end

  it 'começa desligado, já com o WhatsApp escolhido e os textos como o cliente os recebe' do
    caixa = caixa_do_celular(account)

    expect(ler).to include('ligado' => false, 'caixaId' => caixa.id, 'caixas' => [{ 'id' => caixa.id, 'nome' => caixa.name }],
                           'caiu' => false, 'emAnalise' => false, 'recusado' => false, 'autorizacao' => nil, 'botoes' => [],
                           'nestaSemana' => 0)
    expect(ler['mensagens'].pluck('dias')).to eq([30, 15, 7])
    expect(ler['mensagens'].first['texto']).to eq(
      'Olá, Ana! Aqui é da equipe Corretora Exemplo. O seu seguro auto da Porto vale até 12/12/2026. Quer renovar? ' \
      'Responda por aqui que a gente cuida.'
    )
    expect(config).to be_nil
  end

  it 'um toque liga, sem funil escolhido, e pede os modelos' do
    caixa = caixa_do_celular(account)

    expect { guardar({ avisarCliente: true }) }.to have_enqueued_job(Carteira::Renovacao::ModelosDoAvisoJob).with(account.id)

    expect(response.parsed_body['aviso']).to include('ligado' => true, 'caixaId' => caixa.id)
    expect(config).to have_attributes(aviso_ligado_em: Time.current, aviso_inbox_id: caixa.id, pipeline_id: nil, user_id: nil)
  end

  it 'ligar de novo não muda desde quando; desligar apaga, e guarda o WhatsApp' do
    caixa = caixa_do_celular(account)
    guardar({ avisarCliente: true })
    ligou_em = config.aviso_ligado_em
    travel 2.days
    guardar({ avisarCliente: true })
    de_novo = config.aviso_ligado_em
    guardar({ avisarCliente: false })

    expect(de_novo).to eq(ligou_em)
    expect(config).to have_attributes(aviso_ligado_em: nil, aviso_inbox_id: caixa.id)
  end

  it 'troca o WhatsApp, e recusa o de outra conta e a caixa que não é WhatsApp' do
    caixa_do_celular(account)
    outra = caixa_do_celular(account, sessao: '5511900002222')
    trocou = guardar({ avisarCliente: true, avisoCaixaId: outra.id })
    recusas = [caixa_do_celular(conta_com_carteira, sessao: '5511900003333'), create(:inbox, account: account)].map do |errada|
      guardar({ avisarCliente: true, avisoCaixaId: errada.id })
      [response.status, response.parsed_body]
    end

    expect(trocou['caixaId']).to eq(outra.id)
    expect(recusas).to all(eq([422, { 'error' => 'caixa_invalida' }]))
    expect(config.aviso_inbox_id).to eq(outra.id)
  end

  it 'trocar só o WhatsApp, com o lembrete ligado, também pede os modelos' do
    caixa_do_celular(account)
    outra = caixa_do_celular(account, sessao: '5511900002222')
    pedido = Carteira::Renovacao::ModelosDoAvisoJob
    expect { guardar({ avisoCaixaId: outra.id }) }.not_to have_enqueued_job(pedido)
    guardar({ avisarCliente: true, avisoCaixaId: outra.id })

    expect { guardar({ avisoCaixaId: caixa_oficial(account).id }) }.to have_enqueued_job(pedido).with(account.id)
  end

  it 'sem escolher, fica com o WhatsApp em que estão os clientes da carteira' do
    caixa_do_celular(account)
    dos_clientes = caixa_do_celular(account, sessao: '5511900002222')
    marina = create(:contact, account: account, phone_number: '+5511900000023')
    criar_apolice(marina)
    create(:contact_inbox, contact: marina, inbox: dos_clientes)

    expect(ler['caixaId']).to eq(dos_clientes.id)
  end

  it 'sem WhatsApp na conta, não liga' do
    guardar({ avisarCliente: true })

    expect([response.status, response.parsed_body]).to eq([422, { 'error' => 'sem_whatsapp' }])
    expect(config).to be_nil
  end

  it 'quem não pode mexer nos ajustes não liga' do
    caixa_do_celular(account)
    guardar({ avisarCliente: true }, quem: create(:user, account: account, role: :agent))

    expect([response.status, config]).to eq([401, nil])
  end

  it 'avisa que o WhatsApp escolhido desconectou' do
    caixa = caixa_do_celular(account)
    Waha::Conexao.aberta_da(caixa).update!(conectada_em: 3.days.ago, caiu_em: 1.day.ago, confirmada_em: 1.day.ago)

    expect(ler['caiu']).to be(true)
  end

  describe 'no WhatsApp oficial' do
    let!(:oficial) { caixa_oficial(account) }

    it 'mostra o preço e o texto da autorização enquanto ela falta' do
      expect(ler['autorizacao']).to include('marca' => 'utility', 'preco' => 'R$ 0,035', 'lembretes' => 100, 'exemplo' => 'R$ 3,50',
                                            'versao' => Whatsapp::Templates::AvisoDeConsentimento::VERSAO, 'pode' => true, 'pedida' => false)
      autorizar_custo(account)
      expect(ler['autorizacao']).to be_nil
    end

    it 'mostra os botões que vão no modelo, e quantos seguros entram nesta semana' do
      marina = create(:contact, account: account, phone_number: '+5511900000023')
      criar_apolice(marina, fim_vigencia: Date.new(2026, 12, 14))
      guardar({ avisarCliente: true })

      expect(ler.values_at('botoes', 'nestaSemana')).to eq([['Quero renovar', 'Não quero'], 1])
    end

    it 'diz se a Meta ainda confere, se liberou ou se não aceitou as mensagens' do
      autorizar_custo(account)
      guardar({ avisarCliente: true })
      situacoes = [{ 30 => 'PENDING' }, { 30 => 'REJECTED', 15 => 'APPROVED', 7 => 'PENDING' },
                   { 30 => 'REJECTED', 15 => 'REJECTED', 7 => 'REJECTED' }]

      lidas = situacoes.map do |situacao|
        modelos_do_lembrete(oficial, situacao)
        ler.values_at('emAnalise', 'recusado')
      end

      expect(lidas).to eq([[true, false], [false, false], [false, true]])
    end

    it 'o pedido que dois dias depois não apareceu na Meta conta como não aceito' do
      autorizar_custo(account)
      guardar({ avisarCliente: true })
      antes = ler.values_at('emAnalise', 'recusado')
      travel 49.hours

      expect([antes, ler.values_at('emAnalise', 'recusado')]).to eq([[true, false], [false, true]])
    end

    it 'o administrador que liga não manda pedido a ninguém: ele mesmo autoriza' do
      expect { guardar({ avisarCliente: true }) }.not_to change(Notification, :count)
    end
  end
end
