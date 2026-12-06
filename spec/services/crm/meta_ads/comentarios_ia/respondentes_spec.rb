require 'rails_helper'

# #3306: quem responde em cada rede do post ou anúncio, e quem o dono pode escolher.
RSpec.describe Crm::MetaAds::ComentariosIa::Respondentes do
  let(:account) { create(:account) }
  let(:instagram) { create(:inbox, account: account, name: 'Loja no Instagram') }
  let(:facebook) { create(:inbox, account: account, name: 'Loja no Facebook') }
  let(:care) { create(:crm_meta_ads_comment_care, account: account, target_id: '1790') }
  let(:fonte) do
    instance_double(Crm::MetaAds::ComentariosIa::Fonte,
                    redes: { 'instagram' => { inbox_id: instagram.id, post_id: '1' }, 'facebook' => { inbox_id: facebook.id, post_id: '2' } })
  end
  let(:no_painel) { described_class.new(care: care, fonte: fonte).no_painel }

  def agente(name, **atributos)
    Autonomia::Agents::Agent.create!(account: account, name: name, agent_type: 'custom', status: :active, enabled: true, **atributos)
  end

  def na_porta(agent, caixa)
    Autonomia::Agents::Operate::InboxConnector.new(agent: agent, inbox: caixa).perform(connect: true)
    agent
  end

  before do
    allow(Autonomia::Agents::Config).to receive(:enabled?).and_call_original
    allow(Autonomia::Agents::Config).to receive(:enabled?).with(account).and_return(true)
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-da-conta' })
  end

  it 'sem escolha: o agente de cada caixa, e o motivo da rede que não tem nenhum', :aggregate_failures do
    ana = na_porta(agente('Ana'), instagram)

    expect(no_painel[:responders]).to eq([
                                           { network: 'instagram', caixa: 'Loja no Instagram', motivo: nil, escolhido: false,
                                             agente: { id: ana.id, name: 'Ana', atende_direct: true, so_comentarios: false, lugares: 0 },
                                             direct: { id: ana.id, name: 'Ana' } },
                                           { network: 'facebook', caixa: 'Loja no Facebook', motivo: 'sem_porta', escolhido: false,
                                             agente: nil, direct: nil }
                                         ])
  end

  it 'o escolhido vale nas duas redes, e a tela sabe quem segue a conversa no privado', :aggregate_failures do
    ana = na_porta(agente('Ana'), instagram)
    bia = agente('Bia', config: { 'papel' => 'comentarios' })
    care.update!(agent: bia)

    redes = no_painel[:responders]

    expect(redes.pluck(:escolhido, :motivo)).to eq([[true, nil], [true, nil]])
    expect(redes.pluck(:agente)).to all(eq(id: bia.id, name: 'Bia', atende_direct: false, so_comentarios: true, lugares: 1))
    expect(redes.pluck(:direct)).to eq([{ id: ana.id, name: 'Ana' }, nil])
  end

  it 'só oferece quem responderia agora, da própria conta', :aggregate_failures do
    ana = na_porta(agente('Ana'), instagram)
    bia = agente('Bia', config: { 'papel' => 'comentarios' })
    parado = agente('Caio', config: { 'papel' => 'comentarios' })
    parado.update!(status: :paused)
    na_porta(agente('Lia', agent_type: 'insurance_quote'), facebook)
    Autonomia::Agents::Agent.create!(account: create(:account), name: 'De fora', agent_type: 'custom', status: :active, enabled: true)

    expect(no_painel[:agents]).to eq([{ id: ana.id, name: 'Ana', atende_direct: true, so_comentarios: false, lugares: 0 },
                                      { id: bia.id, name: 'Bia', atende_direct: false, so_comentarios: true, lugares: 0 }])
  end
end
