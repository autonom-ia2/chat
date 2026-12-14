require 'rails_helper'

# #3759: a voz_porta_oficial entra desligada no merge. Este spec prova, de ponta a ponta e sem dublê da decisão, que com
# ela desligada a ligação da caixa da API oficial segue exatamente como antes, mesmo numa conta em que todo o resto está
# pronto para a agente atender (porta configurada, agente_de_voz, agente com "Atender ligações" na hora). O último
# exemplo liga só a flag e mostra a agente entrando: a flag é a única chave.
describe Whatsapp::IncomingCallService do
  let(:account) { conta_da_fase2 }
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', account: account, validate_provider_config: false, sync_templates: false)
  end
  let(:inbox) { channel.inbox }
  let(:provider_call_id) { 'wacid_desligada' }
  let(:sdp_offer) { "v=0\r\n...sdp..." }
  let(:atendente) { create(:user, account: account) }
  let(:agent) { criar_principal(account) }
  # As flags entram antes de criar a caixa: o InboxMember carrega `inbox.account`, e a ligação herda essa instância.
  # Ligada depois, a flag não chegaria à conta que a ligação lê (em produção, cada webhook lê a conta de novo).
  let(:flags) { ['channel_voice', Autonomia::Agents::LigacoesNaTela::FLAG] }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', PORTA_OFICIAL_URL: 'http://porta:8090',
                      PORTA_OFICIAL_API_SEGREDO: 'segredo-da-api-de-teste-com-32-caracteres',
                      PORTA_OFICIAL_AUDIO_SEGREDO: 'segredo-do-audio-de-teste-com-32-caracteres') { example.run }
  end

  before do
    account.enable_features!(*flags)
    channel.update!(provider_config: channel.provider_config.merge('source' => 'embedded_signup', 'calling_enabled' => true))
    create(:inbox_member, inbox: inbox, user: atendente)
    agent.update!(config: agent.config.merge('calls' => { 'inbound' => true,
                                                          'answer' => { 'business_hours' => 'now', 'outside' => 'now' } }))
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, papel: 'porta',
                                          agent_bot: create(:agent_bot, account: account))
    allow(ActionCable.server).to receive(:broadcast)
    # Com a chave da IA a decisão promete no cartão (Decisao#pode_prometer?): sem ela, a ausência da promessa não provaria nada.
    allow(Autonomia::Agents::Voz::Sessao).to receive(:chave).and_return({ api_key: 'k', source: :hook })
  end

  def evento(**dados)
    described_class.new(inbox: inbox, params: { calls: [{ id: provider_call_id, **dados }] }).perform
  end

  def tocar
    evento(from: '15550002222', event: 'connect', session: { sdp: sdp_offer, sdp_type: 'offer' })
    Call.find_by!(provider_call_id: provider_call_id)
  end

  # O with_lock recarrega a ligação: o dublê da Meta fica na caixa que ela devolve (como no call_service_spec).
  def na_meta(call, servico)
    allow(channel).to receive(:provider_service).and_return(servico)
    allow(inbox).to receive(:channel).and_return(channel)
    allow(call).to receive(:inbox).and_return(inbox)
  end

  def desligar
    evento(event: 'terminate', duration: 0, terminate_reason: 'no_answer')
  end

  context 'with voz_porta_oficial off (como entra no merge)' do
    it 'a ligação toca para a equipe, sem agente marcada nem promessa no cartão' do
      expect { tocar }.not_to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob)

      call = Call.find_by!(provider_call_id: provider_call_id)
      expect(call.meta.keys).not_to include(Waha::Ligacoes::Ia::Decisao::PROMESSA, Waha::Ligacoes::Atendimento::RESERVA,
                                            Waha::Ligacoes::Ia::Atendimento::MARCA)
      expect(ActionCable.server).to have_received(:broadcast)
        .with(atendente.pubsub_token, hash_including(event: 'voice_call.incoming', data: hash_including(sdp_offer: sdp_offer)))
      expect(ActionCable.server).not_to have_received(:broadcast).with(anything, hash_including(event: 'voice_call.agente_vai_atender'))
    end

    it 'a equipe atende e recusa na Meta como antes' do
      call = tocar
      servico = instance_double(Whatsapp::Providers::WhatsappCloudService, pre_accept_call: true, accept_call: true, reject_call: true)
      na_meta(call, servico)

      Whatsapp::CallService.new(call: call, agent: atendente, sdp_answer: "v=0\r\n...answer...").accept
      expect(servico).to have_received(:accept_call).with(provider_call_id, "v=0\r\n...answer...")
      expect(call.reload.status).to eq('in_progress')

      outra = create(:call, account: account, inbox: inbox, conversation: call.conversation, contact: call.contact,
                            provider: :whatsapp, direction: :incoming, status: 'ringing', provider_call_id: 'wacid_outra')
      na_meta(outra, servico)
      Whatsapp::CallService.new(call: outra, agent: atendente).reject
      expect(servico).to have_received(:reject_call).with('wacid_outra')
      expect(outra.reload.status).to eq('rejected')
    end

    it 'quando o cliente desliga, nada da porta nem resumo da agente' do
      tocar
      allow(Whatsapp::Ligacoes::PortaOficial).to receive(:new)

      expect { desligar }.not_to have_enqueued_job(Waha::Ligacoes::ResumoJob)
      expect(Whatsapp::Ligacoes::PortaOficial).not_to have_received(:new)
      expect(Call.find_by!(provider_call_id: provider_call_id).status).to eq('no_answer')
      expect(WebMock).not_to have_requested(:any, /porta:8090/)
    end
  end

  context 'with voz_porta_oficial on' do
    let(:flags) { ['channel_voice', Autonomia::Agents::LigacoesNaTela::FLAG, Whatsapp::Ligacoes::PortaOficial::FLAG] }

    it 'a mesma conta passa a ter a agente atendendo, com a promessa no cartão' do
      expect { tocar }.to have_enqueued_job(Waha::Ligacoes::AgenteAtendeJob).with(kind_of(Integer), agent.id)

      expect(Call.find_by!(provider_call_id: provider_call_id).meta[Waha::Ligacoes::Ia::Decisao::PROMESSA]).to include('nome' => agent.name)
      expect(ActionCable.server).to have_received(:broadcast).with(anything, hash_including(event: 'voice_call.agente_vai_atender')).at_least(:once)
    end
  end
end
