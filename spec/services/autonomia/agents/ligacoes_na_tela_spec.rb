require 'rails_helper'

# #3530 — o que a linha e a gaveta "Ligações" da página do agente recebem.
RSpec.describe Autonomia::Agents::LigacoesNaTela do
  let(:account) { conta_da_fase2 }
  let(:agent) { criar_principal(account, config: { 'with_knowledge' => false, 'handoff_strategy' => 'none' }) }

  it 'não vem sem a flag agente_de_voz' do
    expect(described_class.para(agent)).to be_nil
  end

  it 'não vem sem as ligações do WhatsApp liberadas na conta (a caixa não teria a aba Ligações)' do
    account.enable_features!('agente_de_voz')

    expect(described_class.para(agent)).to be_nil
  end

  describe 'com as duas flags' do
    before { account.enable_features!('agente_de_voz', Waha::Ligacoes::Chave::FLAG) }

    it 'diz que falta a chave própria quando a conta só teria a da plataforma' do
      expect(described_class.para(agent)).to include('regra' => nil, 'chave_propria' => false, 'voz' => nil)
    end

    it 'diz se o agente atende cliente agora (desligado no topo da página, a ponte não o chama)' do
      expect(described_class.para(agent)['atende']).to be(true)

      agent.update!(enabled: false)
      expect(described_class.para(agent)['atende']).to be(false)
    end

    # #3642 — a Lia fica sem ligação por enquanto (decisão do Rodrigo, 11/12/2026), mesmo com um `calls` antigo gravado.
    it 'a Lia não tem a gaveta Ligações' do
      lia = Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'insurance_quote', instruction: 'Cote o seguro.',
                                             config: { 'calls' => { 'inbound' => true } })

      expect(described_class.para(lia)).to be_nil
    end

    # #3642 — o contratado sem a instrução de voz dele aparece, mas `pronta` diz que ele ainda não atende; com ela, a
    # tela sai do "preparando".
    it 'diz se a voz está pronta: o agente comum e o contratado com voz.md no GPT-Live sim, sem voz.md não', :aggregate_failures do
      expect(described_class.para(agent)['pronta']).to be(true)

      marca = { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' }
      agent.update!(config: agent.config.merge('contratado' => marca))
      expect(described_class.para(agent)['pronta']).to be(false)

      account.enable_features!(described_class::FLAG_DO_LIVE)
      expect(described_class.para(agent)['pronta']).to be(true)

      allow(Autonomia::Agents::Contratados::Instrucao).to receive(:da_voz).and_return(nil)
      expect(described_class.para(agent)['pronta']).to be(false)
    end

    # #3845 — sem o nome da corretora, quem resolve é a pessoa; sem a instrução de voz ou sem o GPT-Live, a plataforma.
    it 'diz o que falta para o contratado atender: a corretora ou o preparo', :aggregate_failures do
      expect(described_class.para(agent)['falta']).to be_nil

      marca = { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' }
      agent.update!(config: agent.config.merge('contratado' => marca))
      expect(described_class.para(agent)['falta']).to eq('preparo')

      account.enable_features!(described_class::FLAG_DO_LIVE)
      expect(described_class.para(agent)['falta']).to be_nil

      agent.update!(config: agent.config.merge('contratado' => marca.merge('nome_corretora' => '  ')))
      expect(described_class.para(agent)).to include('pronta' => false, 'falta' => 'corretora')

      # O nome do agente também é exigido pela instrução (Contratados::Instrucao) e se escreve no mesmo lugar.
      agent.update!(config: agent.config.merge('contratado' => marca.merge('nome_agente' => '')))
      expect(described_class.para(agent)).to include('pronta' => false, 'falta' => 'corretora')
    end

    # #3662 — a escolha do sotaque só existe no GPT-Live: sem a flag dele, a gaveta não a mostra.
    it 'só traz os sotaques para escolher quando a conta tem o GPT-Live' do
      expect(described_class.para(agent)['sotaques']).to be_nil

      account.enable_features!('agente_voz_live')

      expect(described_class.para(agent)['sotaques']).to eq(Autonomia::Agents::Voz::Sotaque::ESCOLHIVEIS)
    end

    it 'reconhece a chave de IA da conta' do
      stub_request(:get, 'https://api.openai.com/v1/models').to_return(status: 200, body: '{}')
      create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account,
                                 settings: { 'api_key' => 'chave-de-teste' })

      expect(described_class.para(agent)['chave_propria']).to be(true)
    end

    it 'mostra a caixa em que atende primeiro, que não recebe ligação quando não é o WhatsApp com ligações' do
      inbox = create(:inbox, account: account, name: 'Instagram Loja')
      Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, papel: 'porta',
                                            agent_bot: create(:agent_bot, account: account))

      expect(described_class.para(agent)['canal']).to eq('id' => inbox.id, 'nome' => 'Instagram Loja', 'recebe_ligacao' => false,
                                                         'whatsapp' => false, 'oficial' => false, 'coexistencia' => false,
                                                         'teto_de_toques' => nil, 'pausado' => false, 'sem_porta' => false,
                                                         'com_horario' => false)
    end

    it 'sem caixa com ligações, mostra a do WhatsApp antes das outras' do
      instagram = create(:inbox, account: account, name: 'Instagram Loja')
      waha = create(:channel_api, account: account, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                                  additional_attributes: { 'provider' => 'waha', 'session' => 's1' })
      [instagram, waha.inbox].each do |inbox|
        Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, papel: 'porta',
                                              agent_bot: create(:agent_bot, account: account))
      end

      expect(described_class.para(agent)['canal']).to include('id' => waha.inbox.id, 'whatsapp' => true, 'recebe_ligacao' => false)
    end

    # #3759 — com a porta oficial na conta, a caixa da API oficial também recebe ligações; sem ela, nada muda.
    describe 'caixa da API oficial' do
      let(:channel) do
        create(:channel_whatsapp, provider: 'whatsapp_cloud', account: account, validate_provider_config: false, sync_templates: false)
      end

      around do |example|
        with_modified_env(PORTA_OFICIAL_URL: 'http://porta:8090', PORTA_OFICIAL_API_SEGREDO: 'segredo-da-api-de-teste-com-32-caracteres',
                          PORTA_OFICIAL_AUDIO_SEGREDO: 'segredo-do-audio-de-teste-com-32-caracteres') { example.run }
      end

      before do
        account.enable_features!('channel_voice', Whatsapp::Ligacoes::PortaOficial::FLAG)
        channel.update!(provider_config: channel.provider_config.merge('calling_enabled' => true))
        Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: channel.inbox, account: account, papel: 'porta',
                                              agent_bot: create(:agent_bot, account: account))
      end

      def canal
        described_class.para(agent.reload)['canal']
      end

      it 'recebe ligação com as ligações da caixa ligadas', :aggregate_failures do
        expect(canal).to include('id' => channel.inbox.id, 'recebe_ligacao' => true, 'whatsapp' => true, 'oficial' => true,
                                 'coexistencia' => false, 'teto_de_toques' => 3, 'pausado' => false, 'sem_porta' => false)
        expect(described_class.para(agent)['porta_oficial']).to be(true)
        expect(described_class.para(agent)['porta_fora']).to be(false)
      end

      # #3759: a porta fora do ar: a linha diz que as ligações tocam para a equipe (a caixa continua recebendo).
      it 'diz quando a porta está fora do ar' do
        Whatsapp::Ligacoes::SaudeDaPorta.caiu!('timeout')

        expect(described_class.para(agent.reload)).to include('porta_fora' => true)
        expect(canal).to include('recebe_ligacao' => true)
      ensure
        Redis::Alfred.delete(Whatsapp::Ligacoes::SaudeDaPorta::CHAVE)
      end

      # #3759: a aba Ligações da caixa avisa com o nome da agente que atende ali, e só com a porta fora.
      it 'a caixa diz o nome da agente que atende quando a porta está fora; sem agente que atenda, nada', :aggregate_failures do
        agent.update!(config: agent.config.merge('calls' => { 'inbound' => true }))
        expect(Whatsapp::Ligacoes::PortaOficial.fora_na_caixa(channel.inbox)).to be_nil

        Whatsapp::Ligacoes::SaudeDaPorta.caiu!('timeout')
        expect(Whatsapp::Ligacoes::PortaOficial.fora_na_caixa(channel.inbox)).to eq(agent.name)

        agent.update!(config: agent.config.merge('calls' => { 'inbound' => false }))
        expect(Whatsapp::Ligacoes::PortaOficial.fora_na_caixa(channel.inbox)).to be_nil
      ensure
        Redis::Alfred.delete(Whatsapp::Ligacoes::SaudeDaPorta::CHAVE)
      end

      it 'não relê a conta a cada canal oficial: usa a da requisição' do
        Current.account = account
        vinculado = agent.reload
        described_class.para(vinculado, conta: described_class.da_conta(account))
        oficial = vinculado.agent_inboxes.find(&:porta?).inbox.channel
        expect(oficial.association(:account).target).to equal(account)
      ensure
        Current.reset
      end

      it 'sem as ligações ligadas na caixa, ou sem "Receber ligações", manda aos ajustes dela', :aggregate_failures do
        channel.update!(provider_config: channel.provider_config.merge('calling_enabled' => false))
        expect(canal).to include('recebe_ligacao' => false, 'whatsapp' => true, 'oficial' => true)

        channel.update!(provider_config: channel.provider_config.merge('calling_enabled' => true, 'inbound_calls_enabled' => false))
        expect(canal).to include('recebe_ligacao' => false, 'whatsapp' => true, 'oficial' => true, 'pausado' => true)
      end

      it 'em coexistência, não recebe e diz por quê' do
        channel.update!(provider_config: channel.provider_config.merge('signup_is_coexistence' => true))

        expect(canal).to include('recebe_ligacao' => false, 'whatsapp' => false, 'oficial' => false, 'coexistencia' => true,
                                 'sem_porta' => false)
      end

      # #3759: a porta só atende com a channel_voice, que vem junto com a flag da porta (features.yml `implies`).
      it 'com a porta ligada e sem a channel_voice ligada à mão, a caixa oficial recebe do mesmo jeito' do
        account.disable_features!('channel_voice')

        expect(canal).to include('recebe_ligacao' => true, 'whatsapp' => true, 'oficial' => true, 'sem_porta' => false)
      end

      it 'sem a flag da porta, a caixa segue como hoje' do
        account.disable_features!(Whatsapp::Ligacoes::PortaOficial::FLAG)

        expect(described_class.para(agent.reload)).to include('porta_oficial' => false)
        expect(canal).to include('recebe_ligacao' => false, 'whatsapp' => false, 'oficial' => false, 'coexistencia' => false,
                                 'sem_porta' => false)
      end
    end
  end
end
