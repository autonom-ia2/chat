require 'rails_helper'

# A pessoa confirmou a campanha e depois mudou a hora (#4085): criar de novo mandaria duas vezes para o cliente.
RSpec.describe Autonomia::Guide::JaMarcada do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:caixa) { create(:inbox, account: conta, channel: create(:channel_sms, account: conta)) }
  let(:vip) { conta.labels.create!(title: 'vip') }
  let(:operador) { Autonomia::Guide::Contexto.new(account: conta, user: admin) }
  let(:campanha) { confirmada }

  before { create_labelled_contact(account: conta, label: vip, name: 'Ana', phone_number: '+5511911110001') }

  def corpo(titulo: 'Natal', mensagem: 'Oi', daqui: 1.day, publico: vip.id)
    { title: titulo, message: mensagem, inbox_id: caixa.id, scheduled_at: daqui.from_now.beginning_of_hour.iso8601,
      audience: [{ type: 'Label', id: publico }] }
  end

  # A pessoa disse "Sim" no cartão, e a campanha está na conta.
  def confirmada(estado: Autonomia::Guide::Turno::ACAO_FEITA)
    conversa = Autonomia::Guide::Conversa.create!(account: conta, user: admin, titulo: 'x')
    turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'manda', tela: 'home')
    acao = { 'nome' => 'POST campaigns', 'dados' => { 'caminho' => {}, 'corpo' => corpo.deep_stringify_keys }, 'descricao' => { 'frase' => 'Natal' } }
    turno.update!(status: 'done', acao_estado: estado, acao: acao)
    conta.campaigns.create!(corpo).reload
  end

  def chamar(ferramenta, acao, corpo, caminho = {})
    Autonomia::Agents::Tools::Native.const_get(ferramenta).new(
      agent: nil, operador: operador, params: { 'acao' => acao, 'descricao' => 'Fazer.', 'caminho_json' => caminho.to_json,
                                                'corpo_json' => corpo.to_json }
    ).call
  end

  def propor(corpo) = chamar(:GuiaAcao, 'POST campaigns', corpo)

  it 'mudou a hora: o Guia fica sabendo qual é a que existe, e muda ela, sem criar outra', :aggregate_failures do
    campanha
    expect(propor(corpo(daqui: 2.days))).to include('já confirmou esta campanha', { id: campanha.display_id }.to_json)
    expect(operador.proposta).to be_nil

    nova = 2.days.from_now.beginning_of_hour
    expect(chamar(:GuiaExecucao, 'PUT campaigns/:id', { scheduled_at: nova.iso8601 }, { id: campanha.display_id })).to start_with('Feito.')
    expect(campanha.reload.scheduled_at).to eq(nova)
    expect(conta.campaigns.count).to eq(1)
  end

  it 'quer as duas: proposta de novo, ela é preparada', :aggregate_failures do
    campanha
    propor(corpo(daqui: 2.days))

    expect(propor(corpo(daqui: 2.days))).to include('Proposta preparada')
    expect(operador.proposta[:nome]).to eq('POST campaigns')
  end

  it 'em outra conversa, quem quer as duas recebe um cartão que pergunta' do
    campanha
    conversa = Autonomia::Guide::Conversa.create!(account: conta, user: admin, titulo: 'y')
    turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'manda também', tela: 'home')
    2.times { propor(corpo(daqui: 2.days)) }
    Autonomia::Guide::Turno.concluir(turno.pedido_id, { text: 'Confira.', available: true, acao: operador.proposta }, {})

    expect(turno.reload.acao).to include('nome' => 'POST campaigns').and(satisfy { |acao| !acao.key?('ja_foi') })
  end

  it 'já remarcada, voltar à hora do cartão também avisa' do
    original = corpo
    campanha.update!(scheduled_at: 3.days.from_now)

    expect(propor(original)).to include('já confirmou esta campanha')
  end

  it 'a mesma mensagem com outro nome avisa; para outras pessoas ou outra campanha, não', :aggregate_failures do
    campanha
    outra = conta.labels.create!(title: 'novos')
    avisa = ->(pedido) { described_class.new(conta, admin).avisar({ nome: 'POST campaigns', dados: { caminho: {}, corpo: pedido } }).any? }

    expect(avisa.call(corpo(titulo: 'Festas', daqui: 2.days))).to be(true)
    expect(avisa.call(corpo(daqui: 2.days, publico: outra.id))).to be(false)
    expect(avisa.call(corpo(titulo: 'Páscoa', mensagem: 'Boa Páscoa', daqui: 2.days))).to be(false)
  end

  it 'a que já saiu ou foi apagada não segura a nova', :aggregate_failures do
    campanha.update!(campaign_status: :completed)
    expect(propor(corpo(daqui: 2.days))).to include('Proposta preparada')

    campanha.destroy!
    expect(described_class.new(conta, admin).avisar({ nome: 'POST campaigns', dados: { caminho: {}, corpo: corpo(daqui: 2.days) } })).to be_empty
  end

  it 'a que falhou não segura a nova' do
    confirmada(estado: Autonomia::Guide::Turno::ACAO_FALHOU)
    expect(described_class.new(conta, admin).avisar({ nome: 'POST campaigns', dados: { caminho: {}, corpo: corpo(daqui: 2.days) } })).to be_empty
  end
end
