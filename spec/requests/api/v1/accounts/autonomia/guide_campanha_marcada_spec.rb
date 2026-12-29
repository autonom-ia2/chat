require 'rails_helper'

# #4085: depois do "Sim", a campanha marcada para depois não pode parecer enviada. O cartão diz para quando ela está marcada,
# como está na conta, e cancela com um toque.
RSpec.describe 'Guia da Plataforma — campanha marcada pelo cartão', type: :request do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:etiqueta) { conta.labels.create!(title: 'vip') }
  let(:sms) { create(:inbox, account: conta, name: 'Vendas', channel: create(:channel_sms, account: conta)) }
  let(:dez_horas) { Time.zone.parse('2030-12-23T13:00:00Z') }
  let(:conversa) { Autonomia::Guide::Conversa.create!(account: conta, user: admin, titulo: 'manda a campanha') }
  let(:marcada) { "A campanha \"Natal\" está marcada para 23/12 (segunda), às\u00a010h." }

  before do
    allow(Autonomia::Guide::Seed).to receive(:eligible?).and_return(true)
    conta.update!(reporting_timezone: 'America/Sao_Paulo', locale: 'pt_BR')
    create_labelled_contact(account: conta, label: etiqueta, name: 'Ana', phone_number: '+5511911110001')
    travel_to(dez_horas - 2.days)
  end

  def chamar(acao, corpo)
    post "/api/v1/accounts/#{conta.id}/autonomia/guide/acoes/#{acao}", params: corpo, headers: admin.create_new_auth_token, as: :json
    response.parsed_body if response.body.present?
  end

  # O cartão como o Guia o propõe, já com o "Sim" da pessoa.
  def marcar
    dados = { descricao: 'Mandar a campanha.',
              corpo: { title: 'Natal', inbox_id: sms.id, message: 'Oi', audience: [{ type: 'Label', id: etiqueta.id }],
                       scheduled_at: dez_horas.iso8601 } }
    descricao = I18n.with_locale(:pt_BR) { Autonomia::Guide::Acoes.new(account: conta, user: admin).descrever('POST campaigns', dados) }
    turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'manda', tela: 'home')
    turno.update!(status: 'done', acao: { nome: 'POST campaigns', dados: dados, descricao: descricao })
    turno.reload
    chamar('executar', acao: turno.acao['nome'], dados: turno.acao['dados'], pedido_id: turno.pedido_id)
    turno.reload
  end

  def cancelar(turno) = chamar('recusar', pedido_id: turno.pedido_id, cancelar_campanha: true)&.fetch('execucao')
  def campanha = conta.campaigns.sole
  def reaberto(turno) = I18n.with_locale(:pt_BR) { Autonomia::Guide::Turno.find(turno.id).para_tela['acao_execucao'] }
  def frase(cartao) = cartao['passos'].sole['frase']

  it 'marcada: diz para quando e deixa cancelar, na hora e ao reabrir a conversa', :aggregate_failures do
    turno = marcar
    resposta = response.parsed_body

    expect(resposta).to include('mensagem' => marcada)
    expect(resposta['execucao']).to eq(
      'id' => turno.pedido_id, 'campanha' => { 'situacao' => 'marcada', 'cancela' => true },
      'passos' => [{ 'acao' => 'POST campaigns', 'frase' => marcada, 'ok' => true, 'detalhe' => 'Vai para até 1 pessoa com a etiqueta "vip".' }]
    )
    expect(reaberto(turno)).to eq(resposta['execucao'])
  end

  it 'cancelada aqui: um toque, ninguém recebe, e a conversa reaberta diz o mesmo', :aggregate_failures do
    turno = marcar

    cartao = cancelar(turno)

    expect(conta.campaigns.count).to eq(0)
    expect(frase(cartao)).to eq('A campanha "Natal" foi cancelada. Ninguém recebeu.')
    expect(cartao['campanha']).to eq('situacao' => 'apagada', 'cancela' => false)
    expect(reaberto(turno)).to eq(cartao)
  end

  it 'cancelada em outro lugar: diz isso, sem botão', :aggregate_failures do
    turno = marcar
    campanha.destroy!

    expect(frase(reaberto(turno))).to eq('Marquei a campanha "Natal". Depois, ela foi apagada.')
    expect(reaberto(turno)['campanha']).to include('cancela' => false)
  end

  it 'já saindo: o toque atrasado não apaga nada e mostra a verdade', :aggregate_failures do
    turno = marcar
    campanha.update!(campaign_status: :processing)

    cartao = cancelar(turno)

    expect(campanha).to be_processing
    expect(frase(cartao)).to eq('A campanha "Natal" já começou a sair.')
    expect(cartao['campanha']).to eq('situacao' => 'saindo', 'cancela' => false)
  end

  it 'não deu para cancelar: continua marcada, com o botão', :aggregate_failures do
    turno = marcar
    allow_any_instance_of(Campaign).to receive(:destroy!).and_raise(ActiveRecord::RecordNotDestroyed) # rubocop:disable RSpec/AnyInstance

    cartao = cancelar(turno)

    expect(frase(cartao)).to eq(marcada)
    expect(cartao['campanha']).to eq('situacao' => 'marcada', 'cancela' => true)
  end

  it 'cancelada depois da hora: não garante que ninguém recebeu', :aggregate_failures do
    turno = marcar
    travel_to(dez_horas + 1.minute)

    expect(frase(cancelar(turno))).to eq('A campanha "Natal" foi cancelada.')
    expect(frase(reaberto(turno))).to eq('A campanha "Natal" foi cancelada.')
  end

  it 'público trocado depois: não repete o que o cartão dizia', :aggregate_failures do
    turno = marcar
    campanha.update!(audience: [{ type: 'Label', id: conta.labels.create!(title: 'todos').id }])

    expect(reaberto(turno)['passos'].sole).to include('frase' => marcada)
    expect(reaberto(turno)['passos'].sole).not_to have_key('detalhe')
  end

  it 'a etiqueta ganhou gente: conta de novo', :aggregate_failures do
    turno = marcar
    create_labelled_contact(account: conta, label: etiqueta, name: 'Bia', phone_number: '+5511911110002')

    expect(reaberto(turno)['passos'].sole['detalhe']).to eq('Vai para até 2 pessoas com a etiqueta "vip".')
  end

  it 'parada pela plataforma: diz que está pausada, cancela e abre a tela dela', :aggregate_failures do
    turno = marcar
    CampaignPauses::Pauser.new(campanha, source: 'template', reason_code: 'template_paused').perform

    expect(reaberto(turno)['campanha']).to eq('situacao' => 'pausada', 'cancela' => true, 'tela' => 'campaigns_whatsapp_index')
    expect(frase(cancelar(turno))).to eq('A campanha "Natal" foi cancelada. Quem ainda não tinha recebido não vai mais receber.')
    expect(conta.campaigns.count).to eq(0)
  end

  it 'quem perdeu o acesso com que perguntou não lê a campanha nem a cancela', :aggregate_failures do
    turno = marcar
    turno.update!(diagnostico: turno.diagnostico.merge('acesso' => Autonomia::Guide::AcessoDoTurno.de(conta, admin).marca))
    conta.account_users.find_by(user: admin).update!(role: :agent)

    cancelar(turno)

    expect(response).to have_http_status(:not_found)
    expect(conta.campaigns.count).to eq(1)
  end

  it 'passada para a caixa do site, fica sem data, e a conversa continua abrindo', :aggregate_failures do
    turno = marcar
    campanha.update!(inbox: create(:inbox, account: conta), trigger_rules: { url: 'https://exemplo.com' })

    expect(frase(reaberto(turno))).to eq('A campanha "Natal" está sem data para sair.')
    expect(reaberto(turno)['campanha']).to eq('situacao' => 'sem_data', 'cancela' => false, 'tela' => 'campaigns_livechat_index')
  end

  it 'sem a permissão das Campanhas, diz a data e não cancela', :aggregate_failures do
    turno = marcar
    conta.account_users.find_by(user: admin).update!(role: :agent)

    expect(cancelar(turno)['campanha']).to eq('situacao' => 'marcada', 'cancela' => false)
    expect(conta.campaigns.count).to eq(1)
  end

  it 'o Guia sabe como ela está na próxima pergunta', :aggregate_failures do
    turno = marcar
    memoria = -> { I18n.with_locale(:pt_BR) { Autonomia::Guide::Memorias::Feitos.new(account: conta, user: admin).bloco } }

    expect(memoria.call).to include(marcada)
    cancelar(turno)
    expect(memoria.call).to include('foi cancelada. Ninguém recebeu.')
  end

  # #4082: a pessoa pede, e o Guia marca na hora, sem cartão de confirmar.
  describe 'marcada direto, a pedido' do
    let(:contexto) { Autonomia::Guide::Contexto.new(account: conta, user: admin) }

    def pedir(nome)
      contexto.executar('POST campaigns', { descricao: "Marcar #{nome}.",
                                            corpo: { title: nome, inbox_id: sms.id, message: 'Oi', scheduled_at: dez_horas.iso8601,
                                                     audience: [{ type: 'Label', id: etiqueta.id }] } }.with_indifferent_access)
    end

    def cartao = I18n.with_locale(:pt_BR) { contexto.execucao.reload.resumo }

    def cancelar_o_passo(passo, quem: admin)
      post "/api/v1/accounts/#{conta.id}/autonomia/guide/acoes/recusar",
           params: { execucao_id: contexto.execucao.id, passo: passo, cancelar_campanha: true }, headers: quem.create_new_auth_token, as: :json
      response.parsed_body['execucao'] if response.body.present?
    end

    it 'cada uma diz para quando e tem o próprio cancelar', :aggregate_failures do
      %w[Natal Páscoa].each { |nome| pedir(nome) }
      expect(cartao['passos'].pluck('campanha')).to eq(%w[Natal Páscoa].each_with_index.map do |nome, passo|
        { 'passo' => passo, 'nome' => nome, 'situacao' => 'marcada', 'cancela' => true }
      end)
      expect(cartao['passos'].first['frase']).to eq(marcada)

      ficou = cancelar_o_passo(0)

      expect(conta.campaigns.pluck(:title)).to eq(['Páscoa'])
      expect(ficou['passos'].first).to include('frase' => 'A campanha "Natal" foi cancelada. Ninguém recebeu.',
                                               'campanha' => { 'passo' => 0, 'nome' => 'Natal', 'situacao' => 'apagada', 'cancela' => false })
      expect(ficou['passos'].last['campanha']).to include('situacao' => 'marcada', 'cancela' => true)
    end

    it 'passados os 5 dias, a conversa ainda mostra como ela está e cancela', :aggregate_failures do
      travel_to(dez_horas - 10.days)
      pedir('Natal')
      turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'manda', tela: 'home')
      turno.update!(status: 'done', execution_id: contexto.execucao.id, passos: cartao['passos'])
      na_conversa = -> { I18n.with_locale(:pt_BR) { Autonomia::Guide::Turno.find(turno.id).para_tela['execucao'] } }
      travel_to(dez_horas - 2.days)
      Autonomia::Guide::LimparExecucoesJob.perform_now

      expect(na_conversa.call['passos'].sole['campanha']).to include('situacao' => 'marcada', 'cancela' => true)
      cancelar_o_passo(0)
      expect(conta.campaigns.count).to eq(0)

      Autonomia::Guide::LimparExecucoesJob.perform_now
      expect(Autonomia::Guide::Execucao.exists?(contexto.execucao.id)).to be(false)
      expect(na_conversa.call['passos'].sole).to include('frase' => 'A campanha "Natal" foi cancelada. Ninguém recebeu.')
      expect(na_conversa.call['passos'].sole['campanha']).to include('cancela' => false)
    end

    it 'quem não vê mais as Campanhas não lê como ela está nem a cancela', :aggregate_failures do
      pedir('Natal')
      conta.account_users.find_by(user: admin).update!(role: :agent)

      expect(cancelar_o_passo(0)['passos'].sole).to include('frase' => 'Marcar Natal.')
      expect(cartao['passos'].sole).not_to have_key('campanha')
      expect(conta.campaigns.count).to eq(1)
    end

    it 'outra pessoa da conta não cancela por aqui', :aggregate_failures do
      pedir('Natal')
      cancelar_o_passo(0, quem: create(:user, account: conta, role: :administrator))

      expect(response).to have_http_status(:not_found)
      expect(conta.campaigns.count).to eq(1)
    end
  end
end
