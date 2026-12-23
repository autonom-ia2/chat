require 'rails_helper'

# #4130: a caixa que perdeu a conexão avisa por si, com o nome dela, uma vez por queda. A vigia padrão "Conexão caída" liga e
# desliga esse aviso e não é mais medida pelo pulso.
RSpec.describe Autonomia::Guide::ConexaoCaida do
  let(:conta) { create(:account, locale: 'pt_BR') }
  let!(:admin) { create(:user, account: conta, role: :administrator) }
  let(:canal) { create(:channel_instagram, account: conta) }
  let(:avisos) { Autonomia::Guide::Aviso.where(account: conta) }
  let(:padrao) { Autonomia::Guide::VigiasPadrao.da_conexao.except(*Autonomia::Guide::VigiasPadrao::SO_DO_ARQUIVO) }

  before do
    allow(TypesafeAi::Config).to receive(:configured?).and_return(false)
    Redis::Alfred.scan_each(match: 'autonomia:guide:pulso*') { |chave| Redis::Alfred.delete(chave) }
  end

  def vigia!(**outros)
    Autonomia::Guide::Vigia.create!(padrao.merge('account' => conta, 'criado_por' => admin, 'origem' => 'padrao', **outros.stringify_keys))
  end

  it 'avisa na hora, uma vez, com o nome da caixa, no sino, e o pulso não repete', :aggregate_failures do
    vigia!

    2.times { canal.prompt_reauthorization! }
    [Time.current, 1.day.from_now, 2.days.from_now].each { |agora| Autonomia::Guide::Pulso.new(conta, agora: agora).perform }

    expect(avisos.sole).to have_attributes(user_id: admin.id, gravidade: 'urgente', sinal: { 'inbox_id' => canal.inbox.id },
                                           texto: a_string_including('Instagram', %("#{canal.inbox.name}")))
    expect(Notification.where(user: admin, notification_type: :guide_alert, primary_actor: avisos.sole)).to exist
  end

  it 'reconectou e caiu de novo: avisa de novo' do
    vigia!
    canal.prompt_reauthorization!
    canal.reauthorized!

    travel_to(1.hour.from_now) { canal.prompt_reauthorization! }

    expect(avisos.count).to eq(2)
  end

  it 'a vigia apagada, pausada ou silenciada não avisa' do
    canal.prompt_reauthorization!
    canal.reauthorized!
    vigia = vigia!(ativa: false)
    canal.prompt_reauthorization!
    canal.reauthorized!
    vigia.update!(ativa: true, silenciada_ate: 1.day.from_now)
    canal.prompt_reauthorization!

    expect(avisos).to be_empty
  end

  it 'vai a quem a vigia escolheu; sem nenhum administrador na lista, vai a todos', :aggregate_failures do
    outro = create(:user, account: conta, role: :administrator)
    vigia = vigia!(para_quem: [outro.id])
    canal.prompt_reauthorization!
    expect(avisos.pluck(:user_id)).to eq([outro.id])

    avisos.delete_all
    canal.reauthorized!
    vigia.update!(para_quem: [create(:user, account: conta, role: :agent).id])
    canal.prompt_reauthorization!
    expect(avisos.pluck(:user_id)).to contain_exactly(admin.id, outro.id)
  end

  # A caixa que nunca terminou de conectar não caiu.
  it 'o e-mail do Google que ainda não entrou na conta não vira aviso' do
    vigia!
    create(:channel_email, account: conta, provider: 'google', provider_config: {})

    Autonomia::Guide::Pulso.new(conta).perform

    expect(avisos).to be_empty
  end

  it 'a vigia que a pessoa pediu ou mudou continua no pulso, do jeito dela', :aggregate_failures do
    vigia!(origem: 'pessoa', nome: 'Me avisa')
    vigia!(gatilho: { 'acima_de' => 0, 'janela_horas' => 1 }, nome: 'Mudei o intervalo')
    canal.prompt_reauthorization!
    expect(avisos).to be_empty

    Autonomia::Guide::Pulso.new(conta).perform

    expect(avisos.sole.texto).to include('Me avisa', 'Mudei o intervalo')
  end
end
