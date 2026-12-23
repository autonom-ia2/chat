require 'rails_helper'

# O começo de uma conversa comprida (#4082, memória PR 5): nenhum turno fica fora do histórico E fora do resumo.
RSpec.describe Autonomia::Guide::ResumoDaConversa do
  include ActiveJob::TestHelper

  let(:conta) { create(:account) }
  let(:pessoa) { create(:user, account: conta, role: :administrator) }
  let(:conversa) { Autonomia::Guide::Conversa.create!(account: conta, user: pessoa, titulo: 'teste') }
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }
  let(:pedidos) { [] }

  before do
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'x' }))
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    allow(cliente).to receive(:create) do |**args|
      pedidos << JSON.parse(args[:input])
      { text: { itens: ["resumo #{pedidos.size}", 'CPF 529.982.247-25'] }.to_json, usage: {} }
    end
  end

  def conversar(numeros, tamanho: 0, marca: { 'permissoes' => ['administrator'], 'caixas' => [], 'times' => [] })
    numeros.each do |n|
      turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: "pergunta #{n}", tela: 'home')
      turno.update!(resposta: "resposta #{n}#{'x' * tamanho}", status: 'done', diagnostico: { 'acesso' => marca })
    end
  end

  def relida = Autonomia::Guide::Conversa.find(conversa.id)
  def comeco = relida.historico.first[:content]
  def atualizar! = relida.resumo_do_comeco.atualizar!

  it 'até 20 turnos a conversa vai inteira e nada é resumido', :aggregate_failures do
    conversar(1..20)

    atualizar!

    expect(pedidos).to be_empty
    expect(relida.historico.size).to eq(40)
    expect(relida.resumo_do_comeco.bloco).to be_nil
  end

  it 'passou disso, os antigos viram resumo e os 10 últimos ficam palavra por palavra', :aggregate_failures do
    conversar(1..21)

    atualizar!

    expect(pedidos.first['turnos'].pluck('texto')).to eq((1..11).flat_map { |n| ["pergunta #{n}", "resposta #{n}"] })
    expect(comeco).to eq('pergunta 12')
    expect(relida.resumo_do_comeco.bloco).to include('resumo 1', '[número terminado em 25]')
    expect(relida.resumo_texto).not_to include('529.982.247-25')
  end

  it 'o começo do histórico não muda até o resumo andar de novo, e o resumo seguinte parte do anterior', :aggregate_failures do
    conversar(1..21)
    atualizar!
    conversar(22..31)
    atualizar!
    expect([comeco, pedidos.size]).to eq(['pergunta 12', 1])

    conversar(32..32)
    atualizar!
    expect([comeco, pedidos.size]).to eq(['pergunta 23', 2])
    expect(pedidos.last['resumo_ate_aqui']).to include('resumo 1')
  end

  it 'turno comprido enche o histórico antes: o resumo anda pelo tamanho também' do
    conversar(1..9, tamanho: 3_900)

    atualizar!

    expect(comeco).to eq('pergunta 7')
  end

  it 'a conversa antiga é resumida por partes, sem pular turno', :aggregate_failures do
    conversar(1..60)

    atualizar!

    lidos = pedidos.flat_map { |pedido| pedido['turnos'].pluck('texto') } + relida.historico.pluck(:content)
    expect(lidos).to eq((1..60).flat_map { |n| ["pergunta #{n}", "resposta #{n}"] })
  end

  it 'começo sem nada para guardar anda assim mesmo, sem pagar de novo pela mesma leitura', :aggregate_failures do
    conversar(1..21)
    allow(cliente).to receive(:create).and_return({ text: { itens: [] }.to_json, usage: {} })

    2.times { atualizar! }

    expect(cliente).to have_received(:create).once
    expect(comeco).to eq('pergunta 12')
    expect(relida.resumo_do_comeco.bloco).to be_nil
  end

  it 'a mensagem junta fica com o pedido que respondeu por ela' do
    conversar(1..21)
    pedido, junta = conversa.turnos.reload.to_a.values_at(10, 11)
    junta.update!(status: 'junto', resposta: nil, diagnostico: { 'junto_de' => pedido.pedido_id })

    atualizar!

    expect(relida.historico.first(3).pluck(:content)).to eq(['pergunta 11', 'pergunta 12', 'resposta 11'])
  end

  it 'um pedido com mais mensagens juntas do que o lote sai inteiro' do
    conversar(1..35)
    pedido, *juntas = conversa.turnos.reload.first(25)
    juntas.each { |junta| junta.update!(status: 'junto', resposta: nil, diagnostico: { 'junto_de' => pedido.pedido_id }) }

    atualizar!

    expect(comeco).to eq('pergunta 26')
  end

  it 'o turno que ainda está sendo respondido não entra no resumo' do
    conversar(1..21)
    conversa.turnos.reload[4].update!(status: 'pending', resposta: nil)

    atualizar!

    expect(comeco).to eq('pergunta 5')
  end

  it 'falhou: a janela não anda e nada se perde', :aggregate_failures do
    conversar(1..21)
    allow(cliente).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error, 'fora')

    atualizar!

    expect(comeco).to eq('pergunta 1')
    expect(relida.resumo_ate_turno_id).to be_nil
  end

  it 'não muda a data da conversa, que ordena a lista da pessoa' do
    conversar(1..21)

    antes = relida.updated_at
    atualizar!

    expect(relida.updated_at).to eq(antes)
  end

  it 'quem deixou de ser administrador não recebe o resumo feito com aquele acesso, e ele é refeito', :aggregate_failures do
    conversar(1..21)
    atualizar!
    conta.account_users.find_by(user: pessoa).update!(role: :agent)

    expect(relida.resumo_do_comeco.bloco).to be_nil
    expect(comeco).to eq('pergunta 1')

    atualizar!
    expect(pedidos.last['resumo_ate_aqui']).to eq('')
    expect(pedidos.last['turnos'].pluck('quem').uniq).to eq(['pessoa'])
    expect(relida.resumo_do_comeco.bloco).to include('resumo 2')
  end

  it 'agenda só quando a conversa passa do limite' do
    conversar(1..20)
    expect { relida.resumo_do_comeco.agendar }.not_to have_enqueued_job(Autonomia::Guide::ResumoDaConversaJob)

    conversar(21..21)
    expect { relida.resumo_do_comeco.agendar }.to have_enqueued_job(Autonomia::Guide::ResumoDaConversaJob).with(conversa.id)
  end

  it 'a fila fora do ar não derruba a resposta' do
    conversar(1..21)
    allow(Autonomia::Guide::ResumoDaConversaJob).to receive(:set).and_raise(Redis::CannotConnectError)

    expect { relida.resumo_do_comeco.agendar }.not_to raise_error
  end
end
