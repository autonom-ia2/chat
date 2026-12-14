require 'rails_helper'

describe Waha::Ligacoes::Escuta do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:atendente) { create(:user, account: account, role: :agent, name: 'Carla', display_name: 'Carla') }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Rodrigo', display_name: 'Rodrigo') }
  let(:admin_na_conta) { AccountUser.find_by(account: account, user: admin) }
  let(:motor) { instance_double(Waha::Ligacoes::Motor, endereco_do_audio: 'wss://motor/audio?token=t') }
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1',
                  status: 'in_progress', accepted_by_agent: atendente, started_at: 2.minutes.ago)
  end

  before do
    allow(Waha::EngineCapabilities).to receive(:listen_calls?).and_return(true)
    allow(Waha::Ligacoes::Motor).to receive(:da_ligacao).and_return(motor)
    allow(ActionCable.server).to receive(:broadcast)
  end

  def pedir(ligacao = call, quem = admin_na_conta)
    described_class.new(call: ligacao, account_user: quem, remote_address: '10.0.0.1').pedir!
  end

  def ouvintes!(ligacao, *users)
    lista = users.map { |user| { 'id' => "u#{user.id}", 'user_id' => user.id, 'nome' => user.available_name, 'desde' => 1 } }
    ligacao.update!(meta: ligacao.meta.to_h.merge('ouvintes' => lista))
  end

  describe '#pedir!' do
    it 'devolve o som de quem ouve, com o id da pessoa, e escreve no histórico quem ouviu e quem atendia' do
      resposta = pedir

      expect(resposta).to include(audio_url: 'wss://motor/audio?token=t', ouvinte: "u#{admin.id}")
      expect(resposta[:formato]).to include(taxa: 16_000, canais: 2, esquerdo: 'cliente', direito: 'atendente')
      expect(motor).to have_received(:endereco_do_audio).with('C1', ouvinte: "u#{admin.id}")

      linha = Enterprise::AuditLog.find_by(auditable: call, action: 'listen')
      expect(linha.user).to eq(admin)
      expect(linha.remote_address).to eq('10.0.0.1')
      expect(linha.audited_changes).to include('display_id' => conversation.display_id, 'inbox_id' => inbox.id,
                                               'atende' => 'Carla', 'atende_tipo' => 'pessoa')
    end

    it 'na ligação da agente de IA, o histórico diz o nome dela' do
      agente = Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'custom', status: :active, enabled: true)
      call.update!(accepted_by_agent: nil, meta: { 'agente_ia' => agente.id })

      pedir

      expect(Enterprise::AuditLog.find_by(auditable: call, action: 'listen').audited_changes)
        .to include('atende' => 'Bia', 'atende_tipo' => 'agente_ia')
    end

    it 'recusa a ligação que já acabou e a que ainda toca, sem histórico' do
      call.update!(status: 'completed')
      expect { pedir }.to raise_error(described_class::Recusa) { |erro| expect([erro.codigo, erro.status]).to eq(['ligacao_acabou', :conflict]) }

      call.update!(status: 'ringing')
      expect { pedir }.to raise_error(described_class::Recusa) { |erro| expect([erro.codigo, erro.status]).to eq(['nao_atendida', :conflict]) }
      expect(Enterprise::AuditLog.where(action: 'listen')).to be_empty
    end

    it 'recusa quando o motor da caixa não deixa ouvir' do
      allow(Waha::EngineCapabilities).to receive(:listen_calls?).and_return(false)

      expect { pedir }.to raise_error(described_class::Recusa) { |erro| expect(erro.codigo).to eq('sem_recurso') }
      expect(motor).not_to have_received(:endereco_do_audio)
    end

    it 'recusa o quarto ouvinte com o nome de quem já ouve, mas deixa quem já está voltar' do
      ouvintes = create_list(:user, 3, account: account, role: :agent)
      ouvintes!(call, *ouvintes)

      expect { pedir }.to raise_error(described_class::Recusa) do |erro|
        expect([erro.codigo, erro.dados[:ouvintes]]).to eq(['lotada', ouvintes.map(&:available_name)])
      end

      ouvintes!(call, admin, *ouvintes.first(2))
      expect(pedir).to include(ouvinte: "u#{admin.id}")
    end

    context 'with an official API inbox' do
      let(:oficial) do
        create(:channel_whatsapp, provider: 'whatsapp_cloud', account: account, sync_templates: false, validate_provider_config: false)
      end
      let(:conversa_oficial) { create(:conversation, inbox: oficial.inbox, account: account) }
      let(:ligacao_oficial) do
        create(:call, account: account, inbox: oficial.inbox, conversation: conversa_oficial, provider: :whatsapp,
                      provider_call_id: 'wacid.1', status: 'in_progress')
      end

      before { allow(Whatsapp::Ligacoes::PortaOficial).to receive(:na_conta?).and_return(true) }

      it 'só ouve a ligação da agente, e só com a porta anunciando "listen"' do
        allow(Whatsapp::Ligacoes::SaudeDaPorta).to receive(:ouve?).and_return(true)
        expect { pedir(ligacao_oficial) }.to raise_error(described_class::Recusa) { |erro| expect(erro.codigo).to eq('sem_recurso') }

        ligacao_oficial.update!(meta: { 'agente_ia' => 7 })
        expect(pedir(ligacao_oficial)).to include(audio_url: 'wss://motor/audio?token=t')

        allow(Whatsapp::Ligacoes::SaudeDaPorta).to receive(:ouve?).and_return(false)
        expect { pedir(ligacao_oficial) }.to raise_error(described_class::Recusa) { |erro| expect(erro.codigo).to eq('sem_recurso') }
      end
    end
  end

  describe '.pode? e .em_andamento' do
    let(:supervisora) { create(:user, account: account, role: :agent) }
    let(:supervisora_na_conta) { AccountUser.find_by(account: account, user: supervisora) }

    it 'o agente sem a chave não ouve nada; com a chave, só as ligações em andamento das caixas dele' do
      outra_caixa = create(:inbox, account: account)
      call
      create(:call, account: account, inbox: outra_caixa, conversation: create(:conversation, inbox: outra_caixa, account: account),
                    provider: :waha, status: 'in_progress')
      create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, status: 'completed')

      expect(described_class.em_andamento(supervisora_na_conta)).to be_empty

      account.enable_features!('custom_roles')
      supervisora_na_conta.update!(custom_role: create(:custom_role, account: account, permissions: ['call_listen']))
      create(:inbox_member, user: supervisora, inbox: inbox)

      expect(described_class.pode?(supervisora_na_conta.reload)).to be(true)
      expect(described_class.em_andamento(supervisora_na_conta)).to contain_exactly(call)
      expect(described_class.em_andamento(admin_na_conta).count).to eq(2)
    end

    it 'na caixa em que o funil restringe a pessoa, a conversa que ela não vê fica de fora (e o pedido não a acha)' do
      call
      account.enable_features!('custom_roles')
      supervisora_na_conta.update!(custom_role: create(:custom_role, account: account, permissions: ['call_listen']))
      create(:inbox_member, user: supervisora, inbox: inbox)
      Crm::InboxAgentAccess.create!(account: account, inbox: inbox, user: supervisora, all_pipelines: false, triage: false)

      expect(described_class.em_andamento(supervisora_na_conta.reload)).to be_empty
      expect(described_class.alcance(supervisora_na_conta)).to be_empty
    end
  end

  describe '.dados' do
    it 'diz quem liga, quem atende, quem ouve e se dá para ouvir' do
      ouvintes!(call, admin)

      dados = described_class.dados(call)

      expect(dados).to include(id: call.id, conversation_display_id: conversation.display_id, inbox_name: inbox.name, ouvir: 'pode',
                               atende: { tipo: 'pessoa', user_id: atendente.id, nome: 'Carla' },
                               ouvintes: [{ user_id: admin.id, nome: admin.available_name }])

      ouvintes!(call, *create_list(:user, 3, account: account))
      expect(described_class.dados(call)[:ouvir]).to eq('lotada')

      allow(Waha::EngineCapabilities).to receive(:listen_calls?).and_return(false)
      expect(described_class.dados(call)[:ouvir]).to eq('sem_recurso')
    end
  end
end
