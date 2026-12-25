require 'rails_helper'

# #4087 (5.9): ela cola a chave da OpenAI dela, a plataforma confere, guarda e liga o agente sozinha.
RSpec.describe 'Primeiros passos: a chave da OpenAI', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account, name: 'Pneus Sul', locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:canal) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { canal.inbox }
  let(:base) { "/api/v1/accounts/#{account.id}/primeiros_passos" }
  let(:nossa) { 'sk-da-plataforma' }
  let(:dela) { 'sk-proj-da-pessoa-1234567890' }
  let(:json) { { 'Content-Type' => 'application/json' } }
  let(:guardada) { account.hooks.find_by(app_id: 'crm_kanban_ai')&.settings.to_h['api_key'] }
  let!(:agente) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Duda', agent_type: 'custom', mode: :manual, status: :draft, enabled: false,
                                     instruction: 'Você é a Duda.', config: { 'primeiros_passos' => true, 'with_knowledge' => false })
  end

  around { |exemplo| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { exemplo.run } }

  before do
    account.update!(internal_attributes: { 'autonomia_agents_enabled' => true })
    account.enable_features!('primeiros_passos_conversados')
    create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: nossa)
    stub_request(:get, 'https://api.openai.com/v1/models').to_return(status: 200, body: '{"data":[]}')
  end

  def chamar(verbo, caminho, quem: admin, **params)
    process(verbo, "#{base}/#{caminho}", params: params, headers: quem.create_new_auth_token, as: :json)
    response.parsed_body
  end

  def teste(verbo = :get, acao = '')
    chamar(verbo, "teste#{acao}?inbox_id=#{inbox.id}")
  end

  def openai(status, corpo)
    stub_request(:post, 'https://api.openai.com/v1/responses')
      .to_return(status: status, body: corpo.to_json, headers: json)
  end

  def serve = openai(200, { model: 'gpt', output_text: 'ok', usage: {} })
  def sem_credito = openai(429, { error: { code: 'insufficient_quota', message: 'quota' } })

  # A mensagem chega e, passada a espera por outras linhas, o agente responde.
  def cliente_escreve(texto)
    conversa = create(:conversation, account: account, inbox: inbox)
    mensagem = create(:message, account: account, inbox: inbox, conversation: conversa, message_type: :incoming, content: texto)
    %w[trigger settle].each { |fase| Autonomia::Agents::Operate::ReplyJob.perform_now(conversa.id, mensagem.id, fase) }
  end

  def testar_e_tocar_em_ligar
    teste(:post)
    teste(:post, '/ligar')
  end

  it 'não existe sem a flag nem para quem não é administrador' do
    chamar(:post, 'chave', quem: create(:user, account: account, role: :agent), api_key: dela)
    expect(response).to have_http_status(:not_found)

    account.disable_features!('primeiros_passos_conversados')
    chamar(:post, 'chave', api_key: dela)
    expect(response).to have_http_status(:not_found)
  end

  it 'a chave certa fica guardada e liga o agente' do
    serve
    expect(testar_e_tocar_em_ligar).to include('situacao' => 'chave', 'motivo' => 'falta_chave', 'limite' => false)
    expect(chamar(:get, '')['caixa_do_teste']).to eq(inbox.id)

    expect(chamar(:post, 'chave', api_key: " #{dela}\n")).to eq('situacao' => 'certa')
    expect(agente.reload).to be_atende_cliente
    expect(teste).to eq('situacao' => 'ligado')
    expect(guardada).to eq(dela)
  end

  it 'com a chave dela, a nossa não é mais usada em nenhuma chamada' do
    com_a_dela = serve
    testar_e_tocar_em_ligar
    chamar(:post, 'chave', api_key: dela)
    expect(Crm::Ai::CredentialResolver.new(account: account).resolve).to include(api_key: dela, source: :hook)

    # O atendimento de verdade, depois de ligado.
    cliente_escreve('Tem pneu?')

    expect(com_a_dela.with(headers: { 'Authorization' => "Bearer #{dela}" })).to have_been_requested.at_least_twice
    expect(a_request(:any, /openai/).with(headers: { 'Authorization' => "Bearer #{nossa}" })).not_to have_been_made
  end

  it 'a chave errada não é guardada, e ela cola outra' do
    openai(401, { error: { code: 'invalid_api_key' } })
    testar_e_tocar_em_ligar

    expect(chamar(:post, 'chave', api_key: dela)).to eq('situacao' => 'errada')
    expect(guardada).to be_nil
    expect(teste).to include('situacao' => 'chave', 'falta' => nil)

    serve
    expect(chamar(:post, 'chave', api_key: dela)).to eq('situacao' => 'certa')
    expect(agente.reload).to be_atende_cliente
  end

  it 'texto que não é chave nem vai à OpenAI' do
    expect(chamar(:post, 'chave', api_key: 'não achei a chave')).to eq('situacao' => 'errada')
    expect(a_request(:any, /openai/)).not_to have_been_made
  end

  it 'sem crédito, guarda a chave e a tela diz o que falta' do
    sem_credito
    testar_e_tocar_em_ligar

    expect { chamar(:post, 'chave', api_key: dela) }.to have_enqueued_job(Onboarding::ConferirChaveJob).once
    expect(response.parsed_body).to eq('situacao' => 'sem_credito')
    expect(guardada).to eq(dela)
    expect(teste).to include('situacao' => 'chave', 'falta' => 'sem_credito')
    expect(agente.reload).to be_draft

    # A tela confere também, e não abre outro job.
    expect { chamar(:post, 'chave') }.not_to have_enqueued_job(Onboarding::ConferirChaveJob)
  end

  it 'o crédito entra depois: o agente liga sozinho, sem ninguém na tela' do
    sem_credito
    testar_e_tocar_em_ligar
    chamar(:post, 'chave', api_key: dela)

    desde = Onboarding::Chave::Etapa.new(account.reload).espera['desde']
    expect { Onboarding::ConferirChaveJob.perform_now(account.id, desde) }
      .to have_enqueued_job(Onboarding::ConferirChaveJob).with(account.id, desde)

    serve
    expect { Onboarding::ConferirChaveJob.perform_now(account.id, desde) }.not_to have_enqueued_job(Onboarding::ConferirChaveJob)
    expect(agente.reload).to be_atende_cliente
  end

  describe 'enquanto a dela não serve, a conta segue com a nossa' do
    let(:em_uso) { Crm::Ai::CredentialResolver.new(account: Account.find(account.id)).resolve }

    # A OpenAI recusa a dela e aceita a nossa.
    def so_a_nossa_serve(status, corpo)
      serve
      stub_request(:post, 'https://api.openai.com/v1/responses').with(headers: { 'Authorization' => "Bearer #{dela}" })
                                                                .to_return(status: status, body: corpo.to_json, headers: json)
    end

    {
      'sem_credito' => [429, { error: { code: 'insufficient_quota', message: 'quota' } }],
      'sem_resposta' => [503, { error: { message: 'fora' } }]
    }.each do |falta, (status, corpo)|
      it "#{falta}: o Guia e o teste usam a nossa, e a dela assume quando passa a servir" do
        so_a_nossa_serve(status, corpo)
        testar_e_tocar_em_ligar
        expect(chamar(:post, 'chave', api_key: dela)).to eq('situacao' => falta)
        expect(guardada).to eq(dela)
        expect(em_uso).to include(api_key: nossa, source: :system)
        expect(teste).to include('situacao' => 'chave', 'falta' => falta)

        serve
        desde = Onboarding::Chave::Etapa.new(account.reload).desde
        Onboarding::ConferirChaveJob.perform_now(account.id, desde)
        expect(agente.reload).to be_atende_cliente
        expect(Crm::Ai::CredentialResolver.new(account: account.reload).resolve).to include(api_key: dela, source: :hook)
      end
    end

    it 'a conversa do teste continua sendo respondida, com a nossa' do
      sem_credito
      testar_e_tocar_em_ligar
      chamar(:post, 'chave', api_key: dela)

      serve
      cliente_escreve(account.reload.internal_attributes.dig('agente_em_teste', 'texto'))
      respostas = a_request(:post, 'https://api.openai.com/v1/responses')
      expect(respostas.with(headers: { 'Authorization' => "Bearer #{nossa}" })).to have_been_made.at_least_once
      # A dela só foi à OpenAI na conferência.
      expect(a_request(:post, 'https://api.openai.com/v1/responses').with(headers: { 'Authorization' => "Bearer #{dela}" })).to have_been_made.once
    end

    it 'colada em duas abas ao mesmo tempo, a segunda não derruba a espera' do
      sem_credito
      segunda_aba = Onboarding::Chave::Etapa.new(Account.find(account.id))
      chamar(:post, 'chave', api_key: dela)
      expect(segunda_aba.receber(dela)).to eq('sem_credito')
      expect(em_uso).to include(api_key: nossa, source: :system)
    end

    it 'outra aba guarda uma chave sem crédito no meio: o resultado da primeira não vale para ela' do
      outra = "#{dela}-nova"
      serve
      stub_request(:post, 'https://api.openai.com/v1/responses')
        .with(headers: { 'Authorization' => "Bearer #{outra}" })
        .to_return(status: 429, body: { error: { code: 'insufficient_quota' } }.to_json, headers: json)
      primeira = Onboarding::Chave::Etapa.new(Account.find(account.id))
      allow(primeira).to receive(:guardar!).and_wrap_original do |guardar, chave|
        guardar.call(chave)
        Onboarding::Chave::Etapa.new(Account.find(account.id)).receber(outra)
      end

      expect(primeira.receber(dela)).to eq('sem_resposta')
      expect(guardada).to eq(outra)
      expect(em_uso).to include(api_key: nossa, source: :system)
    end

    it 'com a flag desligada na espera, a dela assume quando o crédito entra, e o agente espera a flag' do
      sem_credito
      testar_e_tocar_em_ligar
      chamar(:post, 'chave', api_key: dela)
      desde = Onboarding::Chave::Etapa.new(account.reload).desde
      account.disable_features!('primeiros_passos_conversados')

      serve
      Onboarding::ConferirChaveJob.perform_now(account.id, desde)
      expect(em_uso).to include(api_key: dela, source: :hook)
      expect(agente.reload).to be_draft

      account.reload.enable_features!('primeiros_passos_conversados')
      Onboarding::ConferirChaveJob.perform_now(account.id, desde)
      expect(agente.reload).to be_atende_cliente
    end

    it 'outra aba troca a chave na hora de ela assumir: o agente não liga' do
      sem_credito
      testar_e_tocar_em_ligar
      chamar(:post, 'chave', api_key: dela)
      serve
      etapa = Onboarding::Chave::Etapa.new(account.reload)
      allow(etapa).to receive(:seguir).and_wrap_original do |seguir, *args, **opcoes|
        account.hooks.find_by(app_id: 'crm_kanban_ai').update!(settings: { 'api_key' => "#{dela}-nova", 'enabled' => true })
        seguir.call(*args, **opcoes)
      end

      expect(etapa.conferir).to eq('sem_resposta')
      expect(agente.reload).to be_draft
    end

    it 'o crédito entra meses depois, com a flag desligada: a dela assume, e o agente liga quando a flag volta' do
      sem_credito
      testar_e_tocar_em_ligar
      chamar(:post, 'chave', api_key: dela)
      desde = Onboarding::Chave::Etapa.new(account.reload).desde

      serve
      account.disable_features!('primeiros_passos_conversados')
      travel_to(100.days.from_now) do
        expect { Onboarding::ConferirChaveJob.perform_now(account.id, desde) }.to have_enqueued_job(Onboarding::ConferirChaveJob)
        account.reload.enable_features!('primeiros_passos_conversados')
        Onboarding::ConferirChaveJob.perform_now(account.id, desde)
      end
      expect(agente.reload).to be_atende_cliente
      expect(em_uso).to include(api_key: dela, source: :hook)
    end

    it 'a OpenAI recusa a dela por um tempo: a conta segue com a nossa, e a dela assume quando volta' do
      sem_credito
      testar_e_tocar_em_ligar
      chamar(:post, 'chave', api_key: dela)
      openai(401, { error: { code: 'invalid_api_key' } })
      expect(chamar(:post, 'chave')).to eq('situacao' => 'errada')
      expect(em_uso).to include(api_key: nossa, source: :system)

      serve
      Onboarding::ConferirChaveJob.perform_now(account.id, Onboarding::Chave::Etapa.new(account.reload).desde)
      expect(agente.reload).to be_atende_cliente
    end

    it 'a conta desliga a integração na espera: não volta para a nossa' do
      sem_credito
      testar_e_tocar_em_ligar
      chamar(:post, 'chave', api_key: dela)
      account.hooks.find_by(app_id: 'crm_kanban_ai').update!(settings: { 'api_key' => dela, 'enabled' => false })
      expect(em_uso).to be_nil
    end

    it 'a conta desliga a integração na espera: o pedido acaba, e outra chave no futuro não liga o agente' do
      sem_credito
      testar_e_tocar_em_ligar
      chamar(:post, 'chave', api_key: dela)
      desde = Onboarding::Chave::Etapa.new(account.reload).desde
      integracao = account.hooks.find_by(app_id: 'crm_kanban_ai')
      integracao.update!(settings: { 'api_key' => dela, 'enabled' => false })
      account.disable_features!('primeiros_passos_conversados')
      expect { Onboarding::ConferirChaveJob.perform_now(account.id, desde) }.not_to have_enqueued_job(Onboarding::ConferirChaveJob)

      serve
      account.reload.enable_features!('primeiros_passos_conversados')
      integracao.update!(settings: { 'api_key' => dela, 'enabled' => true })
      Onboarding::ConferirChaveJob.perform_now(account.id, desde)
      expect(agente.reload).to be_draft
      expect(em_uso).to include(api_key: dela, source: :hook)
    end

    it 'a integração já estava desligada: guardar uma chave sem crédito não traz a nossa' do
      account.hooks.create!(app_id: 'crm_kanban_ai', status: :disabled, settings: { 'api_key' => 'velha', 'enabled' => false })
      sem_credito
      chamar(:post, 'chave', api_key: dela)
      expect(em_uso).to include(api_key: dela, source: :hook)
    end

    it 'o crédito entrou e o agente não pôde ligar: a dela já vale' do
      sem_credito
      testar_e_tocar_em_ligar
      chamar(:post, 'chave', api_key: dela)
      create(:agent_bot_inbox, inbox: inbox, agent_bot: create(:agent_bot, account: account))

      serve
      Onboarding::ConferirChaveJob.perform_now(account.id, Onboarding::Chave::Etapa.new(account.reload).desde)
      expect(agente.reload).to be_draft
      expect(em_uso).to include(api_key: dela, source: :hook)
    end
  end

  it 'a nossa acabou e a dela deixou de valer: a tela continua pedindo outra, na caixa do teste' do
    teste(:post)
    sem_credito
    InstallationConfig.where(name: 'CAPTAIN_OPEN_AI_API_KEY').destroy_all
    chamar(:post, 'chave', api_key: dela)
    expect(chamar(:get, '')['caixa_do_teste']).to eq(inbox.id)

    openai(401, { error: { code: 'invalid_api_key' } })
    expect(chamar(:post, 'chave')).to eq('situacao' => 'errada')
    expect(teste).to eq('situacao' => 'chave', 'falta' => 'sem_resposta', 'limite' => true)
  end

  it 'trouxe a chave sem ter tocado em ligar: fica guardada, e quem liga é ela' do
    teste(:post)
    serve
    expect(chamar(:post, 'chave', api_key: dela)).to eq('situacao' => 'certa')
    expect(guardada).to be_present
    expect(agente.reload).to be_draft
    expect(teste).to include('chave_propria' => true)
  end

  it 'guardou a chave por Configurações: a etapa confere essa, e liga' do
    testar_e_tocar_em_ligar
    account.hooks.create!(app_id: 'crm_kanban_ai', status: :enabled, settings: { 'api_key' => dela })
    expect(teste).to include('situacao' => 'chave', 'falta' => 'sem_resposta')

    serve
    expect(chamar(:post, 'chave')).to eq('situacao' => 'certa')
    expect(agente.reload).to be_atende_cliente
  end

  it 'a conta dela não tem o modelo do agente: não fica esperando à toa' do
    openai(404, { error: { code: 'model_not_found' } })
    testar_e_tocar_em_ligar
    expect(chamar(:post, 'chave', api_key: dela)).to eq('situacao' => 'errada')
    expect(guardada).to be_nil
  end

  it 'a flag desligou no meio ou a conferência quebrou: a espera continua' do
    sem_credito
    testar_e_tocar_em_ligar
    chamar(:post, 'chave', api_key: dela)
    desde = Onboarding::Chave::Etapa.new(account.reload).desde

    account.disable_features!('primeiros_passos_conversados')
    expect { Onboarding::ConferirChaveJob.perform_now(account.id, desde) }.to have_enqueued_job(Onboarding::ConferirChaveJob)
    expect(agente.reload).to be_draft

    account.enable_features!('primeiros_passos_conversados')
    allow(Onboarding::Chave::Conferencia).to receive(:de).and_raise(ActiveRecord::LockWaitTimeout)
    expect { Onboarding::ConferirChaveJob.perform_now(account.id, desde) }.to have_enqueued_job(Onboarding::ConferirChaveJob)
  end

  it 'uma integração antiga com outro endereço não recebe a chave dela' do
    account.hooks.create!(app_id: 'crm_kanban_ai', status: :disabled,
                          settings: { 'api_key' => 'velha', 'api_base' => 'https://outro.exemplo', 'enabled' => false })
    serve
    expect(chamar(:post, 'chave', api_key: dela)).to eq('situacao' => 'certa')

    expect(a_request(:any, /outro.exemplo/)).not_to have_been_made
    expect(Crm::Ai::CredentialResolver.new(account: account).resolve).to include(api_key: dela, api_base: 'https://api.openai.com')
  end

  it 'liga só o agente que ela pediu, e não outro rascunho' do
    sem_credito
    testar_e_tocar_em_ligar
    agente.update_columns(deleted_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    outro = Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'custom', mode: :manual, status: :draft, enabled: false,
                                             instruction: 'Você é a Bia.', config: { 'primeiros_passos' => true })

    serve
    chamar(:post, 'chave', api_key: dela)
    expect(outro.reload).to be_draft
  end

  it 'a caixa está com outro robô quando o crédito entra: o pedido fica, e liga quando ele sai' do
    sem_credito
    testar_e_tocar_em_ligar
    chamar(:post, 'chave', api_key: dela)
    desde = Onboarding::Chave::Etapa.new(account.reload).espera['desde']
    robo = create(:agent_bot_inbox, inbox: inbox, agent_bot: create(:agent_bot, account: account))

    serve
    expect { Onboarding::ConferirChaveJob.perform_now(account.id, desde) }.to have_enqueued_job(Onboarding::ConferirChaveJob)
    expect(agente.reload).to be_draft

    robo.destroy!
    Onboarding::ConferirChaveJob.perform_now(account.id, desde)
    expect(agente.reload).to be_atende_cliente
  end

  it 'a conferência da chave antiga não vale para a que ela acabou de colar' do
    sem_credito
    testar_e_tocar_em_ligar
    chamar(:post, 'chave', api_key: dela)
    etapa = Onboarding::Chave::Etapa.new(account.reload)
    allow(Onboarding::Chave::Conferencia).to receive(:de) do
      account.hooks.find_by(app_id: 'crm_kanban_ai').update!(settings: { 'api_key' => "#{dela}-nova", 'enabled' => true })
      'errada'
    end

    expect { etapa.conferir(sozinho: true) }.not_to(change { etapa.espera })
  end

  it 'a instalação usa outro endereço: a chave dela vai só para a OpenAI' do
    create(:installation_config, name: 'CAPTAIN_OPEN_AI_ENDPOINT', value: 'https://outro.exemplo')
    serve
    expect(chamar(:post, 'chave', api_key: dela)).to eq('situacao' => 'certa')
    expect(a_request(:any, /outro.exemplo/)).not_to have_been_made
  end

  it 'a chave não vai para a fila' do
    sem_credito
    testar_e_tocar_em_ligar
    chamar(:post, 'chave', api_key: dela)

    expect(enqueued_jobs.to_json).not_to include(dela)
  end

  it 'trouxe a chave dias depois, com o teste já vencido: liga do mesmo jeito' do
    serve
    testar_e_tocar_em_ligar

    travel_to(4.days.from_now) do
      expect(teste).to include('situacao' => 'chave')
      expect(chamar(:post, 'chave', api_key: dela)).to eq('situacao' => 'certa')
    end
    expect(agente.reload).to be_atende_cliente
  end

  it 'a nossa acabou antes do oi: com a dela, o teste segue e ninguém é ligado sem ela pedir' do
    serve
    InstallationConfig.where(name: 'CAPTAIN_OPEN_AI_API_KEY').destroy_all
    expect(teste(:post)).to eq('situacao' => 'chave', 'falta' => nil, 'limite' => true)

    expect(chamar(:post, 'chave', api_key: dela)).to eq('situacao' => 'certa')
    expect(agente.reload).to be_draft
    expect(teste(:post)).to include('situacao' => 'esperando', 'chave_propria' => true)
  end
end
