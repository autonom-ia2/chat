require 'rails_helper'

# #2469: a regra de quem escreve, uma só para o motor (Escrita, coberta em escrita_spec com cada motivo) e para a tela
# de Agentes. Aqui, o que só a tela usa: o agente da porta vem mesmo quando ele não escreve (a tela diz quem é e por
# quê), e nunca o de uma caixa de outra conta.
RSpec.describe Crm::MetaAds::ComentariosIa::Porta do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:care) { create(:crm_meta_ads_comment_care, account: account, target_id: '1790') }

  def na_porta(caixa, **atributos)
    agente = Autonomia::Agents::Agent.create!(account: caixa.account, name: 'Porta', agent_type: 'custom', status: :active,
                                              enabled: true, **atributos)
    Autonomia::Agents::Operate::InboxConnector.new(agent: agente, inbox: caixa).perform(connect: true)
    agente
  end

  before do
    allow(Autonomia::Agents::Config).to receive(:enabled?).and_call_original
    allow(Autonomia::Agents::Config).to receive(:enabled?).with(account).and_return(true)
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-da-conta' })
  end

  it 'o agente da porta escreve: sem motivo' do
    agente = na_porta(inbox)

    porta = described_class.new(care: care, inbox: inbox)

    expect([porta.agente, porta.motivo]).to eq([agente, nil])
  end

  it 'a Lia na porta: o agente vem, com o motivo de não escrever' do
    agente = na_porta(inbox, agent_type: 'insurance_quote')

    porta = described_class.new(care: care, inbox: inbox)

    expect([porta.agente, porta.motivo]).to eq([agente, 'lia'])
  end

  # #3270: o agente contratado com os dias grátis vencidos e sem a liberação não responde comentário.
  describe 'agente contratado na porta' do
    let(:agente) do
      contratado = Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', status: :active, enabled: true,
                                                    instruction: 'retrato',
                                                    config: { 'contratado' => { 'modelo' => 'seguro_viagem_universal' } })
      Autonomia::Agents::AgentInbox.create!(agent: contratado, inbox: inbox, account: account,
                                            agent_bot: create(:agent_bot, account: account))
      contratado
    end

    it 'no grátis, escreve' do
      agente
      expect(described_class.new(care: care, inbox: inbox).motivo).to be_nil
    end

    it 'pausado: porta parada; liberado, volta a escrever' do
      agente.update_columns(created_at: 8.days.ago) # rubocop:disable Rails/SkipsModelValidations
      expect(described_class.new(care: care, inbox: inbox).motivo).to eq('porta_parada')

      Autonomia::Agents::Contratados::Liberacao.atribuir(account, ['seguro_viagem_universal'])
      account.save!
      expect(described_class.new(care: care, inbox: inbox.reload).motivo).to be_nil
    end
  end

  # #3306: o dono escolhe quem responde neste post ou anúncio.
  describe 'agente escolhido no cuidado' do
    let(:bia) do
      Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'custom', status: :active, enabled: true,
                                       config: { 'papel' => 'comentarios' })
    end

    before { care.update!(agent: bia) }

    it 'responde no lugar do agente da caixa, e também na caixa sem agente' do
      expect(described_class.new(care: care, inbox: inbox)).to have_attributes(agente: bia, motivo: nil, escolhido?: true)

      na_porta(inbox)
      expect(described_class.new(care: care, inbox: inbox)).to have_attributes(agente: bia, motivo: nil)
    end

    it 'parado, não passa a vez ao da caixa: diz que está parado' do
      na_porta(inbox)
      bia.update!(status: :paused, enabled: false)

      expect(described_class.new(care: care.reload, inbox: inbox)).to have_attributes(agente: bia, motivo: 'porta_parada')
    end

    it 'excluído, também não passa a vez' do
      na_porta(inbox)
      Autonomia::Agents::SoftDelete.new(agent: bia, actor: nil).perform

      expect(described_class.new(care: care.reload, inbox: inbox)).to have_attributes(agente: bia, motivo: 'porta_parada')
    end

    it 'os motivos da conta e da caixa continuam valendo' do
      outra = create(:inbox)

      expect(described_class.new(care: care, inbox: nil)).to have_attributes(agente: nil, motivo: 'sem_caixa')
      expect(described_class.new(care: care, inbox: outra)).to have_attributes(agente: nil, motivo: 'outra_conta')

      allow(Autonomia::Agents::Config).to receive(:enabled?).with(account).and_return(false)
      expect(described_class.new(care: care, inbox: inbox).motivo).to eq('agentes_desligados')

      Integrations::Hook.where(account: account).destroy_all
      expect(described_class.new(care: care.reload, inbox: inbox).motivo).to eq('sem_chave')
    end
  end

  it 'sem escolha, é o agente da caixa' do
    agente = na_porta(inbox)

    expect(described_class.new(care: care, inbox: inbox)).to have_attributes(agente: agente, escolhido?: false)
  end

  it 'caixa de outra conta: nenhum agente, nem o que está na porta dela' do
    outra = create(:inbox)
    na_porta(outra)

    porta = described_class.new(care: care, inbox: outra)

    expect([porta.agente, porta.motivo]).to eq([nil, 'outra_conta'])
  end

  it 'sem caixa: nenhum agente' do
    porta = described_class.new(care: care, inbox: nil)

    expect([porta.agente, porta.motivo]).to eq([nil, 'sem_caixa'])
  end
end
