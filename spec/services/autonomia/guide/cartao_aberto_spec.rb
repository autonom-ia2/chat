require 'rails_helper'

# O cartão da campanha ainda sem resposta, e a pessoa pede de novo (#4085): "muda para segunda" troca, "manda também na segunda" soma.
RSpec.describe Autonomia::Guide::CartaoAberto do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:caixa) { create(:inbox, account: conta, channel: create(:channel_sms, account: conta)) }
  let(:vip) { conta.labels.create!(title: 'vip') }
  let(:conversa) { Autonomia::Guide::Conversa.create!(account: conta, user: admin, titulo: 'x') }
  let(:antigo) { responder(perguntar.tap { |operador| propor(operador, corpo) }) }

  before do
    create_labelled_contact(account: conta, label: vip, name: 'Ana', phone_number: '+5511911110001')
    antigo
  end

  def corpo(titulo: 'Natal', daqui: 1.day)
    { title: titulo, message: titulo, inbox_id: caixa.id, scheduled_at: daqui.from_now.beginning_of_hour.iso8601,
      audience: [{ type: 'Label', id: vip.id }] }
  end

  def perguntar
    turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'x', tela: 'home')
    Autonomia::Guide::Contexto.new(account: conta, user: admin, turno_id: turno.id)
  end

  def responder(operador)
    turno = Autonomia::Guide::Turno.find(operador.turno_id)
    Autonomia::Guide::Turno.concluir(turno.pedido_id, { text: 'Confira.', available: true, acao: operador.proposta }, {})
    turno.reload
  end

  def propor(operador, corpo, caminho = {})
    Autonomia::Agents::Tools::Native::GuiaAcao.new(
      agent: nil, operador: operador, params: { 'acao' => 'POST campaigns', 'descricao' => 'Mandar.', 'caminho_json' => caminho.to_json,
                                                'corpo_json' => corpo.to_json }
    ).call
  end

  it 'pergunta antes de mexer no cartão, e a mudança deixa um só', :aggregate_failures do
    operador = perguntar
    segunda = corpo(daqui: 2.days)
    expect(propor(operador, segunda)).to include('esperando a resposta da pessoa', { no_lugar_de: antigo.id }.to_json)
    expect(antigo.reload.acao_estado).to be_nil

    expect(propor(operador, segunda, { no_lugar_de: antigo.id })).to include('Proposta preparada')
    novo = responder(operador)
    expect(antigo.reload.acao_estado).to eq('cancelada')
    expect(novo.acao).to include('no_lugar_de' => [antigo.pedido_id], 'dados' => hash_including('caminho' => {}))
  end

  it 'a pessoa confirmou o antigo enquanto o Guia mudava: a nova chega parada' do
    operador = perguntar
    propor(operador, corpo(daqui: 2.days))
    antigo.update!(acao_estado: Autonomia::Guide::Turno::ACAO_FEITA,
                   diagnostico: { Autonomia::Guide::ConferenciaDaAcao::COMECOU_EM => 1.minute.from_now.iso8601(6) })
    propor(operador, corpo(daqui: 2.days), { no_lugar_de: antigo.id })

    expect(responder(operador).acao).to include('ja_foi' => true)
  end

  it 'confirmado no meio, muda a campanha que existe: nada fica pendente', :aggregate_failures do
    operador = perguntar
    propor(operador, corpo(daqui: 2.days))
    antigo.update!(acao_estado: Autonomia::Guide::Turno::ACAO_FEITA)
    conta.campaigns.create!(corpo)

    expect(propor(operador, corpo(daqui: 2.days), { no_lugar_de: antigo.id })).to include('já confirmou esta campanha')
    expect(operador.proposta).to be_nil
  end

  it 'mais um envio: ficam os dois', :aggregate_failures do
    operador = perguntar
    2.times { propor(operador, corpo(daqui: 2.days)) }

    expect(responder(operador).acao).to include('nome' => 'POST campaigns')
    expect(conversa.turnos.reload.map(&:acao_estado)).to eq([nil, nil])
  end

  it 'o Guia terminou sem dizer: ficam os dois', :aggregate_failures do
    operador = perguntar
    propor(operador, corpo(daqui: 2.days))

    expect(responder(operador).acao).to include('nome' => 'POST campaigns')
    expect(conversa.turnos.reload.map(&:acao_estado)).to eq([nil, nil])
  end

  it 'o número que não existe não troca nada: pergunta de novo' do
    expect(propor(perguntar, corpo(daqui: 2.days), { no_lugar_de: 0 })).to include({ no_lugar_de: antigo.id }.to_json)
  end

  it 'a igual e outra campanha seguem sem pergunta', :aggregate_failures do
    expect(propor(perguntar, corpo)).to include('Proposta preparada')
    expect(propor(perguntar, corpo(titulo: 'Páscoa', daqui: 2.days))).to include('Proposta preparada')
  end
end
