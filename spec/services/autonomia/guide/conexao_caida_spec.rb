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

  after { canal.reauthorized! }

  def vigia!(**outros)
    Autonomia::Guide::Vigia.create!(padrao.merge('account' => conta, 'criado_por' => admin, 'origem' => 'padrao', **outros.stringify_keys))
  end

  it 'avisa na hora, uma vez, com o nome da caixa, no sino, e o pulso não repete', :aggregate_failures do
    vigia = vigia!

    2.times { canal.prompt_reauthorization! }
    [Time.current, 1.day.from_now, 2.days.from_now].each { |agora| Autonomia::Guide::Pulso.new(conta, agora: agora).perform }

    expect(avisos.sole).to have_attributes(user_id: admin.id, gravidade: 'urgente', texto: a_string_including('Instagram', %("#{canal.inbox.name}")),
                                           sinal: { 'inbox_id' => canal.inbox.id, 'vigia_id' => vigia.id })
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

  it 'a caixa que caiu com a vigia silenciada é avisada, uma vez, quando ela volta a valer', :aggregate_failures do
    vigia!(silenciada_ate: 1.day.from_now)
    canal.prompt_reauthorization!
    Autonomia::Guide::Pulso.new(conta).perform
    expect(avisos).to be_empty

    travel_to(2.days.from_now) { 2.times { Autonomia::Guide::Pulso.new(conta).perform } }

    expect(avisos.sole.texto).to include(canal.inbox.name)
  end

  it 'a entrega que falhou é refeita no próximo pulso', :aggregate_failures do
    vigia!
    allow(Autonomia::Guide::TextoDoAviso).to receive(:new).and_raise(StandardError, 'fora')
    canal.prompt_reauthorization!
    expect(avisos).to be_empty

    allow(Autonomia::Guide::TextoDoAviso).to receive(:new).and_call_original
    Autonomia::Guide::Pulso.new(conta).perform

    expect(avisos.count).to eq(1)
  end

  it 'a notificação falhou com uma pessoa: o próximo pulso completa só a dela, sem repetir nada', :aggregate_failures do
    outro = create(:user, account: conta, role: :administrator)
    vigia!
    fora = true
    allow(Notification).to receive(:create!).and_wrap_original do |original, **dados|
      raise StandardError, 'fila fora' if fora && dados[:user] == outro

      original.call(**dados)
    end
    canal.prompt_reauthorization!
    expect(Notification.where(notification_type: :guide_alert).pluck(:user_id)).to eq([admin.id])

    fora = false
    2.times { Autonomia::Guide::Pulso.new(conta).perform }

    expect(avisos.pluck(:user_id)).to contain_exactly(admin.id, outro.id)
    expect(Autonomia::Guide::Turno.where(account_id: conta.id).pluck(:user_id)).to contain_exactly(admin.id, outro.id)
    expect(Notification.where(notification_type: :guide_alert).pluck(:user_id)).to contain_exactly(admin.id, outro.id)
  end

  it 'o pulso que roda na hora da queda já acha o instante dela, e não repete o aviso', :aggregate_failures do
    vigia!
    allow(Autonomia::Guide::Pulso).to receive(:agora) { |account| Autonomia::Guide::Pulso.new(account).perform }

    canal.prompt_reauthorization!

    expect(avisos.pluck(:chave)).to eq(["canal_caiu:#{admin.id}:#{canal.inbox.id}:#{canal.desconectado_desde}"])
  end

  it 'a marca só perde o prazo depois da entrega: o processo que cai no meio não cala a queda', :aggregate_failures do
    vigia!
    prazo = nil
    allow(Autonomia::Guide::TextoDoAviso).to receive(:new).and_wrap_original do |original, *args|
      prazo ||= Redis::Alfred.ttl(described_class.marca(canal))
      original.call(*args)
    end

    canal.prompt_reauthorization!

    expect(prazo).to be_between(1, described_class::ENTREGANDO.to_i)
    expect(Redis::Alfred.ttl(described_class.marca(canal))).to eq(-1)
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

  # #4081: a vigia muda de dono, e o aviso da caixa não se perde nem se repete.
  it 'quem criou a vigia deixou de ser administrador: ela passa a outro, e a caixa que caiu é avisada uma vez', :aggregate_failures do
    criador = create(:user, account: conta, role: :administrator)
    vigia = vigia!(criado_por: criador, silenciada_ate: 1.day.from_now)
    canal.prompt_reauthorization!
    conta.account_users.find_by(user: criador).update!(role: :agent)

    travel_to(2.days.from_now) { 2.times { Autonomia::Guide::Pulso.new(conta).perform } }

    expect(vigia.reload).to have_attributes(ativa: true, criado_por_id: admin.id)
    expect(avisos.pluck(:user_id).uniq).to eq([admin.id])
    expect(avisos.where(gravidade: 'urgente').sole.texto).to include(canal.inbox.name)
    expect(avisos.where.not(gravidade: 'urgente').sole.texto).to include('Conexão caída')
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
