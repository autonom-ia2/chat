require 'rails_helper'

# #3306 — o agente que só responde comentários: não tem caixa e trabalha nos posts e anúncios em que foi escolhido.
RSpec.describe Autonomia::Agents::Agent do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:bia) { agente('Bia', config: { 'papel' => 'comentarios' }) }

  def agente(nome, **attrs)
    described_class.create!({ account: account, name: nome, agent_type: 'custom', status: :active, enabled: true }.merge(attrs))
  end

  it 'reconhece a marca' do
    expect(bia.so_comentarios?).to be(true)
    expect(agente('Ana').so_comentarios?).to be(false)
  end

  describe 'onde trabalha' do
    it 'tem onde trabalhar enquanto cuida de ao menos um post ligado' do
      expect(bia.tem_onde_trabalhar?).to be(false)

      care = create(:crm_meta_ads_comment_care, account: account, agent: bia)
      expect(described_class.find(bia.id).tem_onde_trabalhar?).to be(true)

      care.update!(status: 'paused')
      expect(described_class.find(bia.id).tem_onde_trabalhar?).to be(false)
    end

    it 'dá a mesma resposta com os cuidados pré-carregados, sem outra consulta' do
      create(:crm_meta_ads_comment_care, account: account, agent: bia)
      solta = agente('Solta', config: { 'papel' => 'comentarios' })
      carregados = described_class.includes(:cuidados_de_comentarios).where(id: [bia.id, solta.id]).index_by(&:id)

      consultas = 0
      contar = ->(*, payload) { consultas += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
      respostas = ActiveSupport::Notifications.subscribed(contar, 'sql.active_record') do
        [bia.id, solta.id].map { |id| carregados[id].tem_onde_trabalhar? }
      end

      expect(respostas).to eq([true, false])
      expect(consultas).to eq(0)
    end

    it 'o agente comum escolhido num post continua precisando de um canal' do
      ana = agente('Ana')
      create(:crm_meta_ads_comment_care, account: account, agent: ana)

      expect(ana.tem_onde_trabalhar?).to be(false)
    end
  end

  describe 'ligar e parar' do
    it 'nasce e liga sem nenhum post: quem o chama é o post escolhido' do
      nova = described_class.new(account: account, name: 'Bia', agent_type: 'custom', status: :active, enabled: true,
                                 config: { 'papel' => 'comentarios' })
      expect(nova.save(context: %i[create ativacao])).to be(true)

      nova.update!(status: :paused, enabled: false)
      expect(nova.update(status: :active, enabled: true)).to be(true)
    end

    it 'pausar o último post não para o agente; voltar a cuidar não liga quem o dono parou' do
      care = create(:crm_meta_ads_comment_care, account: account, agent: bia)
      care.update!(status: 'paused')
      expect(bia.reload).to have_attributes(status: 'active', enabled: true)

      bia.update!(status: :paused, enabled: false)
      care.update!(status: 'on')
      expect(bia.reload).to have_attributes(status: 'paused', enabled: false)
    end
  end

  describe 'nunca atende uma caixa' do
    it 'o InboxConnector recusa, mesmo com ativar, sem deixar robô na caixa' do
      resultado = Autonomia::Agents::Operate::InboxConnector.new(agent: bia, inbox: inbox, ativar: true).perform(connect: true)

      expect(resultado).to have_attributes(status: :error, error: :agent_so_comentarios)
      expect(AgentBotInbox.where(inbox: inbox)).to be_empty
      expect(I18n.exists?('autonomia.agents.operate.connect_errors.agent_so_comentarios', :pt_BR)).to be(true)
    end

    it 'a equipe da caixa recusa' do
      expect { Autonomia::Agents::Areas.vincular!(agent: bia, inbox: inbox, ativar: true) }
        .to raise_error(Autonomia::Agents::Areas::AgenteNaoPodeSerArea)
    end

    it 'o vínculo direto também é recusado' do
      vinculo = Autonomia::Agents::AgentInbox.new(agent: bia, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))

      expect(vinculo).not_to be_valid
      expect(vinculo.errors.attribute_names).to eq([:agent])
    end

    it 'não vira copiloto nem agente dos dois lados' do
      expect(bia.update(actuation: :internal)).to be(false)
      expect(bia.update(actuation: :both)).to be(false)
    end
  end

  it 'o diagnóstico do Guia não manda conectar a um canal quem só responde comentários' do
    bia
    achados = Autonomia::Guide::Diagnostics.run('ai_agent', account: account, user: create(:user, account: account))

    expect(achados).to include(a_string_including('só respondem comentários'))
    expect(achados).not_to include(a_string_including('conecte-o a uma caixa'))
  end

  it 'apagado de vez, o cuidado fica sem agente escolhido' do
    care = create(:crm_meta_ads_comment_care, account: account, agent: bia)

    bia.destroy!

    expect(care.reload.agent_id).to be_nil
  end
end
