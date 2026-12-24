require 'rails_helper'

# Conserto pós-deploy do #3144: o Guia que caiu depois de mexer na conta devolvia "fora do ar" sem dizer o que fez.
# A tela não mostrava o "O que eu fiz" e oferecia "Tentar de novo" — que faria tudo outra vez.
RSpec.describe Autonomia::Guide::Chat do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:chat) { described_class.new(account: conta, user: admin, message: 'cria o contato Ana') }

  def ja_fez(passos)
    execucao = Autonomia::Guide::Execucao.abrir(account: conta, user: admin)
    passos.each { |acao| execucao.registrar_passo(acao: acao, frase: "fiz #{acao}", feito: true) }
    chat.send(:contexto).instance_variable_set(:@execucao, execucao)
    execucao
  end

  before { allow(Autonomia::Guide::Seed).to receive(:ready_agent_for).and_raise(StandardError, 'caiu') }

  it 'caiu depois de mexer na conta: a resposta conta o que ele fez', :aggregate_failures do
    execucao = ja_fez(%w[criar_contato])

    resultado = chat.perform

    expect(resultado).to have_attributes(available: true, do_servidor: true)
    expect(resultado.text).to include('- fiz criar_contato')
    expect(resultado.execucao).to include('id' => execucao.id)
    expect(resultado.execucao['passos'].pluck('acao')).to eq(%w[criar_contato])
  end

  it 'caiu sem ter feito nada: o fora do ar vem sem execução' do
    ja_fez([])

    expect(chat.perform.execucao).to be_nil
  end

  # #936 — sem o cartão, a tela oferecia "Tentar de novo", e a mesma tarefa era planejada outra vez.
  it 'caiu depois de planejar uma tarefa longa: o fora do ar leva o cartão dela' do
    tarefa = Autonomia::Guide::Tarefa.create!(account: conta, user: admin, status: 'amostra_pronta', descricao: 'Arrumar os contatos')
    chat.send(:contexto).tarefa_planejada(tarefa)

    expect(chat.perform).to have_attributes(available: false, tarefa: { 'id' => tarefa.id, 'status' => 'amostra_pronta' })
  end
end
