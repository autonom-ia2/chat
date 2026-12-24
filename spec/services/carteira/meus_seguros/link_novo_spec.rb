require 'rails_helper'

# O pedido de link novo (#4145): a mensagem com o código é atendida sozinha, uma vez, e o agente e o robô não respondem por
# cima. Os dados são fictícios.
RSpec.describe Carteira::MeusSeguros::LinkNovo, :aggregate_failures do
  let(:account) { conta_com_carteira(locale: 'pt_BR') }
  let(:conversa) { create(:conversation, account: account) }
  let(:link) { Carteira::LinkDosSeguros.criar!(conversa.contact) }
  let(:codigo) { described_class.codigo!(link) }

  before { criar_apolice(conversa.contact, dono_documento: '10020030088') }

  def chega(texto, onde: conversa)
    create(:message, account: account, inbox: onde.inbox, conversation: onde, message_type: :incoming, content: texto)
  end

  def respostas = conversa.messages.outgoing

  it 'manda o link novo na mesma conversa, uma vez por mensagem, e a marca cala os outros motores' do
    mensagem = chega("Quero ver meus seguros. Código: #{codigo}")
    described_class.receber!(mensagem)
    expect(described_class.atendida?(mensagem.reload)).to be(true)
    expect(Carteira::MeusSeguros::LinkNovoJob).to have_been_enqueued.with(link.id, mensagem.id)

    2.times { Carteira::MeusSeguros::LinkNovoJob.perform_now(link.id, mensagem.id) }
    expect(respostas.sole.content).to include("/meus-seguros/#{Carteira::LinkDosSeguros.last.publico}#", 'CPF')
    expect(Carteira::LinkDosSeguros.last.id).not_to eq(link.id)
  end

  it 'sem o código inteiro, com o de outra pessoa, vencido ou cancelado, a mensagem segue o atendimento normal' do
    de_outro = create(:conversation, account: account)
    mensagens = [chega('Quero ver meus seguros'), chega("Código: #{codigo.chop}"), chega(codigo, onde: de_outro)]
    link.update!(codigo_expira_em: 1.minute.ago)
    mensagens << chega(codigo)
    link.update!(codigo_expira_em: 1.day.from_now, cancelado_em: Time.current)
    mensagens << chega(codigo)

    mensagens.each { |mensagem| described_class.receber!(mensagem) }
    expect(mensagens.map { |mensagem| described_class.atendida?(mensagem.reload) }.uniq).to eq([false])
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
