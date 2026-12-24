require 'rails_helper'

# #4066 — a opção "Responder sobre o seguro do cliente": o que a tela lê, e o passo que falta.
RSpec.describe Autonomia::Agents::OpcaoDoSeguro, :aggregate_failures do
  let(:account) do
    com_a_carteira!(conta_da_fase2).tap { |conta| conta.enable_features!(Autonomia::Agents::Tools::Native::SegurosDoCliente::FLAG) }
  end
  let(:agent) { criar_principal(account) }

  def oficial(nome)
    canal = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    canal.inbox.tap { |inbox| inbox.update!(name: nome) }
  end

  def por_na(inbox)
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
  end

  it 'nasce desligada, e diz o que falta' do
    create(:channel_api, account: account)
    expect(described_class.para(agent)).to include('ligado' => false, 'tem_seguros' => false, 'canais' => [], 'atende_em' => [])
  end

  it 'diz que há seguro guardado e em qual WhatsApp ele atende, oficial ou por QR Code' do
    outro = oficial('Vendas')
    dele = oficial('Atendimento')
    create(:channel_whatsapp, account: account, provider: 'default', sync_templates: false, validate_provider_config: false)
    create(:channel_api, account: account)
    do_celular = create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha' }).inbox
    do_celular.update!(name: 'Celular')
    create(:carteira_apolice, account: account)
    por_na(dele)
    ligar_o_seguro_no!(agent)

    canais = [[dele, 'Atendimento'], [do_celular, 'Celular'], [outro, 'Vendas']].map do |inbox, nome|
      { 'id' => inbox.id, 'nome' => nome, 'canal' => 'whatsapp' }
    end
    expect(described_class.para(agent.reload)).to eq('ligado' => true, 'tem_seguros' => true, 'canais' => canais, 'atende_em' => [canais.first],
                                                     'oficiais' => canais, 'atende_no' => canais.first)

    por_na(do_celular)
    expect(described_class.para(agent.reload)['atende_em']).to eq(canais.first(2))
  end

  it 'os canais sem número também servem: Instagram, Messenger, site e e-mail' do
    dele = create(:channel_instagram, account: account).inbox
    outros = [create(:channel_widget, account: account), create(:channel_email, account: account)].map(&:inbox) <<
             create(:inbox, account: account, channel: create(:channel_instagram_fb_page, account: account))
    create(:channel_telegram, account: account)
    por_na(dele)

    opcao = described_class.para(agent.reload)
    expect(opcao['canais'].pluck('id')).to match_array([dele, *outros].map(&:id))
    expect(opcao['canais'].pluck('canal')).to match_array(%w[instagram site email messenger])
    expect(opcao['atende_em'].pluck('id')).to eq([dele.id])
  end

  it 'o canal de que ele saiu não conta' do
    por_na(oficial('Atendimento')).update!(deleted_at: Time.current)
    expect(described_class.para(agent.reload)['atende_em']).to eq([])
  end

  it 'não aparece sem a flag, sem a carteira nem para quem não fala com o cliente' do
    expect(described_class.para(criar_ajudante(account))).to be_nil

    sem_a_carteira!(account)
    expect(described_class.da_conta(account)).to be_nil
    com_a_carteira!(account).disable_features!(Autonomia::Agents::Tools::Native::SegurosDoCliente::FLAG)
    expect(described_class.para(agent.reload)).to be_nil
  end

  it 'em uso só com um agente da própria conta que está atendendo' do
    ligar_o_seguro_no!(criar_principal(create(:account)))
    expect(described_class.em_uso?(account)).to be(false)

    ligar_o_seguro_no!(agent)
    expect(described_class.em_uso?(account)).to be(true)
    [{ enabled: false }, { status: :draft }, { status: :paused }, { actuation: :internal }, { deleted_at: Time.current }].each do |fora|
      agent.update_columns(status: :active, enabled: true, actuation: :external, deleted_at: nil, **fora) # rubocop:disable Rails/SkipsModelValidations
      expect(described_class.em_uso?(account)).to be(false)
    end
  end
end
