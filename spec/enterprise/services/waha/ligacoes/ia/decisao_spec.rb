require 'rails_helper'

# #3530 — quando a agente de IA atende a ligação que começou a tocar.
describe Waha::Ligacoes::Ia::Decisao do
  let(:account) { conta_da_fase2 }
  # A caixa WAHA de verdade (Channel::Api com provider waha): é por onde a ligação passa em produção.
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:call) { create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1', status: 'ringing') }
  let(:agent) { criar_principal(account, config: { 'with_knowledge' => false }) }

  # A chave geral dos Agentes (produção: ligada); Operate.authorized_agent_inbox a lê.
  around { |example| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { example.run } }

  before do
    account.enable_features!(Autonomia::Agents::LigacoesNaTela::FLAG)
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, papel: 'porta',
                                          agent_bot: create(:agent_bot, account: account))
  end

  def regra(answer, inbound: true)
    agent.update!(config: agent.config.merge('calls' => { 'inbound' => inbound, 'answer' => answer }))
  end

  def com_caixa(aberta)
    horario = instance_double(Autonomia::Agents::Operate::HorarioDaCaixa, aberta_agora: aberta)
    allow(Autonomia::Agents::Operate::HorarioDaCaixa).to receive(:new).and_return(horario)
  end

  it 'no horário, "depois de 4 toques" agenda para 20 s' do
    regra({ 'business_hours' => 'after_rings', 'rings' => 4 })
    com_caixa(true)

    freeze_time do
      expect { described_class.new(call).agendar }
        .to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob).with(call.id, agent.id).at(20.seconds.from_now)
    end
  end

  it 'avisa o cartão que toca em quantos segundos a agente atende' do
    regra({ 'business_hours' => 'after_rings', 'rings' => 4 })
    com_caixa(true)
    allow(call).to receive(:broadcast_voice_call_event)
    allow(Autonomia::Agents::Voz::Sessao).to receive(:chave).and_return({ api_key: 'k', source: :hook })

    described_class.new(call).agendar

    expect(call).to have_received(:broadcast_voice_call_event).with('agente_vai_atender', agente: agent.name, segundos: 20)
    # A promessa fica na ligação: vai no toque e em quem abre a página com ela tocando.
    expect(call.reload.meta[described_class::PROMESSA]).to include('nome' => agent.name)
  end

  it 'toca antes de pôr o atendimento na fila, e o toque já leva a promessa' do
    regra({ 'business_hours' => 'now' })
    com_caixa(true)
    allow(call).to receive(:broadcast_voice_call_event)
    allow(Autonomia::Agents::Voz::Sessao).to receive(:chave).and_return({ api_key: 'k', source: :hook })
    na_hora_do_toque = {}
    tocar = lambda do
      na_hora_do_toque[:promessa] = call.meta[described_class::PROMESSA]
      na_hora_do_toque[:jobs] = ActiveJob::Base.queue_adapter.enqueued_jobs.count { |job| job[:job] == Waha::Ligacoes::AgenteAtendeJob }
    end

    described_class.new(call).agendar(antes_de_atender: tocar)

    expect(na_hora_do_toque).to include(promessa: include('nome' => agent.name), jobs: 0)
    expect(Waha::Ligacoes::AgenteAtendeJob).to have_been_enqueued.with(call.id, agent.id)
  end

  it 'se o toque falhar, o atendimento da agente entra na fila do mesmo jeito' do
    regra({ 'business_hours' => 'now' })
    com_caixa(true)

    expect { described_class.new(call).agendar(antes_de_atender: -> { raise IOError, 'cabo' }) }.to raise_error(IOError)
    expect(Waha::Ligacoes::AgenteAtendeJob).to have_been_enqueued.with(call.id, agent.id)
  end

  it 'sem agente que atenda, a ligação toca do mesmo jeito' do
    tocou = false

    described_class.new(call).agendar(antes_de_atender: -> { tocou = true })

    expect(tocou).to be(true)
  end

  it 'sem a chave da conta não promete no cartão (o job ainda confere)' do
    regra({ 'business_hours' => 'after_rings', 'rings' => 4 })
    com_caixa(true)
    allow(call).to receive(:broadcast_voice_call_event)
    allow(Autonomia::Agents::Voz::Sessao).to receive(:chave).and_return(nil)

    expect { described_class.new(call).agendar }.to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob)
    expect(call).not_to have_received(:broadcast_voice_call_event)
  end

  it 'fora do horário vale a regra de fora' do
    regra({ 'business_hours' => 'never', 'outside' => 'now' })
    com_caixa(false)

    freeze_time do
      expect { described_class.new(call).agendar }.to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob).at(Time.current)
    end
  end

  it 'a caixa sem horário usa a regra do horário' do
    regra({ 'business_hours' => 'never', 'outside' => 'now' })
    com_caixa(nil)

    expect { described_class.new(call).agendar }.not_to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob)
  end

  it 'não agenda com "Atender ligações" desligado' do
    regra({ 'business_hours' => 'now' }, inbound: false)

    expect { described_class.new(call).agendar }.not_to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob)
  end

  it 'não agenda sem a flag agente_de_voz' do
    regra({ 'business_hours' => 'now' })
    account.disable_features!(Autonomia::Agents::LigacoesNaTela::FLAG)

    expect { described_class.new(call).agendar }.not_to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob)
  end

  it 'nunca assume a ligação que a equipe fez para o cliente (também nasce tocando)' do
    regra({ 'business_hours' => 'now' })
    call.update!(direction: :outgoing)

    expect(described_class.new(call).quem_atende).to be_nil
    expect { described_class.new(call).agendar }.not_to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob)
  end

  it 'não agenda com o agente pausado' do
    regra({ 'business_hours' => 'now' })
    agent.update!(enabled: false)

    expect { described_class.new(call).agendar }.not_to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob)
  end

  context 'when quem fala é decidido como no texto (Operate.authorized_agent_inbox)' do
    before { regra({ 'business_hours' => 'now' }) }

    it 'com o número do cliente fora da lista de teste do piloto, a ligação toca só para a equipe' do
      agent.update!(config: agent.config.merge('test_allowlist_phones' => ['+5511900000099']))
      conversation.contact.update!(phone_number: '+5511900000001')

      expect(described_class.new(call).quem_atende).to be_nil
      expect { described_class.new(call).agendar }.not_to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob)
    end

    it 'com o contratado pausado (acabaram os dias grátis), a ligação toca só para a equipe' do
      allow(Autonomia::Agents::Contratados::Gratis).to receive(:pausado?).and_return(true)

      expect(described_class.new(call).quem_atende).to be_nil
    end

    it 'com Agentes desligados na conta, a ligação toca só para a equipe' do
      account.update!(internal_attributes: account.internal_attributes.merge('autonomia_agents_enabled' => false))

      expect(described_class.new(call).quem_atende).to be_nil
    end

    # #3642 — a Lia fica sem ligação por enquanto (decisão do Rodrigo, 11/12/2026), mesmo com um `calls` antigo gravado.
    context 'with a Lia' do
      let(:agent) do
        Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'insurance_quote', status: :active, enabled: true,
                                         instruction: 'Cote o seguro.', config: { 'with_knowledge' => false })
      end

      it 'não atende, mesmo com "Atender ligações" gravado de antes', :aggregate_failures do
        # Ela é quem responde a conversa no texto: só a regra da Lia segura a voz.
        expect(Autonomia::Agents::Operate.authorized_agent_inbox(conversation)&.agent).to eq(agent)
        expect(described_class.new(call).quem_atende).to be_nil
        expect { described_class.new(call).agendar }.not_to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob)
      end
    end

    # #3642 — o contratado só atende com a instrução inteira: a do WhatsApp (56 a 64 KB) não cabe na ligação, e a de voz
    # (`MODELOS[...][:voz]`) cabe.
    context 'with um contratado' do
      before do
        allow(Autonomia::Agents::Contratados::Gratis).to receive(:pausado?).and_return(false)
        marca = { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' }
        agent.update!(config: agent.config.merge('contratado' => marca))
        account.enable_features!(Autonomia::Agents::LigacoesNaTela::FLAG_DO_LIVE)
      end

      it 'com a instrução de voz do modelo, atende sozinho' do
        expect(described_class.new(call).quem_atende).to eq(agent)
      end

      # A instrução de voz delega ao backend do GPT-Live: sem ele, o cartão não promete a agente.
      it 'com a instrução de voz, na conta sem o GPT-Live, a ligação toca só para a equipe' do
        account.disable_features!(Autonomia::Agents::LigacoesNaTela::FLAG_DO_LIVE)

        expect(described_class.new(call).quem_atende).to be_nil
      end

      it 'sem instrução de voz, com a do WhatsApp, que não cabe, a ligação toca só para a equipe' do
        allow(Autonomia::Agents::Contratados::Instrucao).to receive(:da_voz).and_return(nil)

        expect(described_class.new(call).quem_atende).to be_nil
      end

      it 'com a instrução cabendo, atende' do
        allow(Autonomia::Agents::Voz::Instrucao).to receive(:cabe?).and_return(true)

        expect(described_class.new(call).quem_atende).to eq(agent)
      end
    end

    it 'com o número na lista de teste, a agente atende' do
      agent.update!(config: agent.config.merge('test_allowlist_phones' => ['+5511900000001']))
      conversation.contact.update!(phone_number: '+5511900000001')

      expect(described_class.new(call).quem_atende).to eq(agent)
    end
  end

  describe 'C6 (#3606): o cliente já está com uma pessoa' do
    let(:marina) { create(:user, account: account, role: :agent, name: 'Marina', display_name: 'Marina') }

    before do
      regra({ 'business_hours' => 'after_rings', 'rings' => 4 })
      com_caixa(true)
      conversation.update!(assignee: marina)
      allow(call).to receive(:broadcast_voice_call_event)
      allow(Autonomia::Agents::Voz::Sessao).to receive(:chave).and_return({ api_key: 'k', source: :hook })
    end

    it 'a agente segue a regra da caixa, e a promessa leva o nome da dona para o cartão' do
      freeze_time do
        expect { described_class.new(call).agendar }
          .to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob).with(call.id, agent.id).at(20.seconds.from_now)
      end
      expect(call.reload.meta[described_class::PROMESSA]).to include('dona' => 'Marina')
      expect(call).to have_received(:broadcast_voice_call_event).with('agente_vai_atender', agente: agent.name, segundos: 20, dona: 'Marina')
    end

    it '"não atende" continua não atendendo' do
      regra({ 'business_hours' => 'never' })

      expect { described_class.new(call).agendar }.not_to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob)
    end
  end

  describe 'E1 (#3606): "Vou atender no celular" segura a agente' do
    it 'empurra a hora da promessa para daqui a SEGURA_POR segundos e avisa os cartões' do
      call.update!(meta: { described_class::PROMESSA => { 'nome' => 'Bia', 'ate' => Time.zone.now.to_i + 5 } })
      allow(call).to receive(:broadcast_voice_call_event)

      freeze_time do
        ate = described_class.new(call).segurar!

        expect(ate).to eq(Time.zone.now.to_i + described_class::SEGURA_POR)
        expect(call.reload.meta).to include(described_class::SEGURA => { 'ate' => ate, 'desde' => Time.zone.now.to_i },
                                            described_class::PROMESSA => include('ate' => ate))
        expect(call).to have_received(:broadcast_voice_call_event)
          .with('agente_vai_atender', agente: 'Bia', segundos: described_class::SEGURA_POR)
      end
    end

    it 'nunca encurta a espera que já estava marcada' do
      depois = Time.zone.now.to_i + 60
      call.update!(meta: { described_class::PROMESSA => { 'nome' => 'Bia', 'ate' => depois } })

      expect(described_class.new(call).segurar!).to eq(depois)
    end

    it 'vários toques não empurram a agente para sempre: no máximo SEGURA_ATE depois do primeiro' do
      inicio = Time.zone.now
      travel_to(inicio) { described_class.new(call).segurar! }
      ultima = travel_to(inicio + 50.seconds) { described_class.new(call.reload).segurar! }

      expect(ultima).to eq(inicio.to_i + described_class::SEGURA_ATE)
    end

    it 'não segura a ligação que parou de tocar nem a que a agente já foi chamada a atender' do
      call.update!(meta: { Waha::Ligacoes::AgenteAtendeJob::PEDIDA => true })
      expect(described_class.new(call).segurar!).to be_nil

      call.update!(status: 'no_answer', meta: {})
      expect(described_class.new(call).segurar!).to be_nil
    end
  end

  # #3759: a ligação das caixas da API oficial, pela porta oficial.
  describe 'na caixa da API oficial' do
    let(:channel) do
      create(:channel_whatsapp, provider: 'whatsapp_cloud', account: account, validate_provider_config: false, sync_templates: false)
    end
    let(:inbox) { channel.inbox }
    let(:call) do
      create(:call, account: account, inbox: inbox, conversation: conversation, provider: :whatsapp, provider_call_id: 'wacid.1',
                    status: 'ringing')
    end

    it 'sem a porta oficial, a agente não atende' do
      allow(Whatsapp::Ligacoes::PortaOficial).to receive(:atende?).and_return(false)
      regra({ 'business_hours' => 'now' })
      com_caixa(true)

      expect(described_class.new(call).quem_atende).to be_nil
    end

    it 'com a porta, atende no máximo aos 15 s de toque (a Meta derruba depois)' do
      allow(Whatsapp::Ligacoes::PortaOficial).to receive(:atende?).and_return(true)
      regra({ 'business_hours' => 'after_rings', 'rings' => 8 })
      com_caixa(true)

      freeze_time do
        expect { described_class.new(call).agendar }
          .to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob).with(call.id, agent.id).at(15.seconds.from_now)
      end
    end
  end
end
