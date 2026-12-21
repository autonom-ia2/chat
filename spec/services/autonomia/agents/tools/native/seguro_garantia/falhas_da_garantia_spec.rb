require 'rails_helper'

# #4019: a nota "o sistema da Akad não respondeu" só quando o agente desiste (a segunda falha seguida da mesma ação).
RSpec.describe Autonomia::Agents::Tools::Native::SeguroGarantia::FalhasDaGarantia do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversa) { create(:conversation, account: account, inbox: inbox) }
  let(:contratado) { Autonomia::Agents::Agent.create!(account: account, name: 'Helena', agent_type: 'custom') }

  def tratar(acao: 'cotar_seguro_garantia')
    erro = Autonomia::Seguradoras::Akad::Erro.new(Autonomia::Seguradoras::Akad::Codigos::INDISPONIVEL)
    described_class.tratar(erro, acao: acao, agent: contratado, conversation: conversa)
  end

  def notas
    conversa.messages.where(private: true)
  end

  it 'uma falha só (a nova tentativa deu certo): manda tentar de novo, registra e não deixa nota' do
    expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('indisponivel', hash_including(slug: 'cotar_seguro_garantia'))

    expect(tratar).to eq(described_class::TEXTO_INDISPONIVEL)
    expect(notas.count).to eq(0)
  end

  it 'duas falhas seguidas da mesma ação: uma nota só, e cada falha registrada' do
    expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('indisponivel', anything).exactly(3).times

    3.times { tratar }

    expect(notas.pluck(:content)).to eq([I18n.t('autonomia.contratados.akad.notas.indisponivel')])
  end

  it 'a Akad fora em duas ações seguidas também é desistência: a conta é da conversa' do
    tratar(acao: 'conferir_empresa_garantia')
    tratar

    expect(notas.count).to eq(1)
  end

  it 'falha, a Akad responde a outra ferramenta, falha de novo: sem nota' do
    tratar
    Autonomia::Agents::Tools::SeguradoraSemResposta.respondeu(conversa.id)
    tratar

    expect(notas.count).to eq(0)
  end
end
