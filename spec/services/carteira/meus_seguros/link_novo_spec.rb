require 'rails_helper'

# O pedido de link novo (#4145): a mensagem com o código é atendida sozinha, uma vez, e o agente e o robô não respondem por
# cima. Os dados são fictícios.
RSpec.describe Carteira::MeusSeguros::LinkNovo, :aggregate_failures do
  let(:account) { conta_com_carteira(locale: 'pt_BR') }
  let(:conversa) { create(:conversation, account: account, inbox: caixa_oficial(account)) }
  let(:link) { Carteira::LinkDosSeguros.criar!(conversa.contact) }
  let(:codigo) { described_class.codigo!(link) }

  before { criar_apolice(conversa.contact, dono_documento: '10020030088') }

  def chega(texto, onde: conversa)
    create(:message, account: account, inbox: onde.inbox, conversation: onde, message_type: :incoming, content: texto)
  end

  def respostas = conversa.messages.outgoing

  def atendida?(mensagem) = described_class.atendida?(mensagem.reload)

  def rodar(mensagem) = Carteira::MeusSeguros::LinkNovoJob.perform_now(link.id, mensagem.id)

  it 'manda o link novo na mesma conversa, uma vez por mensagem, e a marca cala os outros motores' do
    mensagem = chega("Quero ver meus seguros. Código: #{codigo}")
    expect(atendida?(mensagem)).to be(true)
    expect(Carteira::MeusSeguros::LinkNovoJob).to have_been_enqueued.with(link.id, mensagem.id)

    2.times { rodar(mensagem) }
    expect(respostas.sole.content).to include("/meus-seguros/#{Carteira::LinkDosSeguros.last.publico}#", 'CPF')
    expect(Carteira::LinkDosSeguros.last.id).not_to eq(link.id)
  end

  it 'sem o código inteiro, com o de outra pessoa, vencido ou cancelado, a mensagem segue o atendimento normal' do
    de_outro = create(:conversation, account: account, inbox: conversa.inbox)
    do_site = create(:conversation, account: account, contact: conversa.contact)
    expect(atendida?(chega('Quero ver meus seguros'))).to be(false)
    expect(atendida?(chega("Código: #{codigo.chop}"))).to be(false)
    expect(atendida?(chega(codigo, onde: de_outro))).to be(false)
    expect(atendida?(chega(codigo, onde: do_site))).to be(false)

    link.update!(codigo_expira_em: 1.minute.ago)
    expect(atendida?(chega(codigo))).to be(false)
    link.update!(codigo_expira_em: 1.day.from_now)
    expect(atendida?(chega(codigo))).to be(true)
    link.update!(cancelado_em: Time.current)
    expect(atendida?(chega(codigo))).to be(false)
  end

  it 'um pedido antigo que roda de novo depois de um mais novo não manda outro link' do
    primeiro = chega(codigo)
    segundo = chega(codigo)
    [primeiro, segundo, primeiro].each { |mensagem| rodar(mensagem) }
    expect(respostas.count).to eq(2)
  end

  it 'o link cancelado depois do pedido não vira outro, e a conversa abre para a equipe' do
    mensagem = chega(codigo)
    conversa.update!(status: :pending)
    link.update!(cancelado_em: Time.current)
    rodar(mensagem)
    expect(respostas).to be_empty
    expect(conversa.reload).to be_open
  end

  it 'se a fila falhar ou recusar, a mensagem segue o atendimento normal' do
    allow(Carteira::MeusSeguros::LinkNovoJob).to receive(:perform_later).and_raise(StandardError)
    expect(atendida?(chega(codigo))).to be(false)
    allow(Carteira::MeusSeguros::LinkNovoJob).to receive(:perform_later).and_return(false)
    expect(atendida?(chega(codigo))).to be(false)
  end

  it 'o listener corre antes do robô da caixa, só na mensagem recebida, e um erro não derruba a mensagem' do
    ouvinte = Carteira::LinkDosSegurosListener.instance
    ouvintes = SyncDispatcher.new.listeners
    expect(ouvintes.index(ouvinte)).to be < ouvintes.index(AgentBotListener.instance)

    allow(described_class).to receive(:receber!).and_raise(StandardError)
    evento = Events::Base.new('message.created', Time.zone.now, message: chega('oi'))
    expect { ouvinte.message_created(evento) }.not_to raise_error
  end

  it 'quando não dá para mandar, a conversa abre para a equipe' do
    conversa.update!(status: :pending)
    mensagem = chega(codigo)
    allow(described_class).to receive(:mandar!).and_raise(StandardError)

    perform_enqueued_jobs { Carteira::MeusSeguros::LinkNovoJob.perform_later(link.id, mensagem.id) }
    expect(conversa.reload).to be_open
  end
end
