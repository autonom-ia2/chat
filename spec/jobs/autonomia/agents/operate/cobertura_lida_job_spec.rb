require 'rails_helper'

# #4066 — o agente disse que já responde, e volta sozinho quando a apólice termina de ser lida. A IA é dublada; o turno, a entrega e a
# marca são os de verdade. Os dados são fictícios.
RSpec.describe Autonomia::Agents::Operate::CoberturaLidaJob, :aggregate_failures, type: :job do
  let(:account) { com_a_carteira!(conta_da_fase2).tap { |conta| conta.enable_features!(Autonomia::Agents::Tools::Native::SegurosDoCliente::FLAG) } }
  let(:agent) { criar_principal(account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversa) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:vinculo) do
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
  end
  let(:apolice) { create(:carteira_apolice, account: account, bem: 'Carro Exemplo 2022 Placa: ABC1D23') }
  let(:pedida_em) { 1.minute.ago.to_i }
  let(:notas) { [] }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_AGENT_MEDIA: 'false', AI_HUMANIZE_DELIVERY: 'false') { example.run }
  end

  before do
    conversa.update!(ai_assignee: vinculo.agent_bot)
    guardar_pdf_na(apolice)
    apolice.update!(coberturas_do_pdf: apolice.pdf.blob_id, coberturas_pedidas_em: Time.zone.at(pedida_em))
    a_ia_responde('Cobre, sim: a franquia do para-brisa é R$ 350,00.')
  end

  def a_ia_responde(texto)
    resposta = Autonomia::Agents::AnswerResult.new(reply: texto, confidence: 0.9, handoff: { should: false, reason: nil }, used_knowledge: [],
                                                   answered_from_knowledge: false)
    allow(Autonomia::Agents::Answerer).to receive(:new) do |**opcoes|
      notas << opcoes[:query]
      instance_double(Autonomia::Agents::Answerer, answer: resposta)
    end
  end

  def lida!
    apolice.update!(coberturas: { 'linhas' => [{ 'nome' => 'Para-brisa', 'contratada' => true, 'franquia' => 'R$ 350,00' }] })
  end

  def rodar(*passo) = described_class.new.perform(conversa.id, agent.id, apolice.id, pedida_em, passo.presence || [0, 0])

  def falas = conversa.messages.reload.where(sender_type: 'AgentBot', private: false).pluck(:content)

  it 'espera a leitura terminar e volta uma vez só, falando do carro sem dizer a placa' do
    expect { rodar }.to have_enqueued_job(described_class).with(conversa.id, agent.id, apolice.id, pedida_em, [1, 0])
    expect(falas).to be_empty

    lida!
    2.times { rodar(1, 0) }
    expect(falas).to eq(['Cobre, sim: a franquia do para-brisa é R$ 350,00.'])
    expect(notas.sole).to include('foi lida', 'Carro Exemplo 2022')
    expect(notas.sole).not_to include('ABC1D23')
  end

  it 'a leitura que não deu certo, a que passou do prazo e a apólice que saiu: o agente avisa em vez de sumir' do
    apolice.update!(coberturas: { 'linhas' => [] })
    rodar
    apolice.update!(coberturas: nil, coberturas_do_pdf: apolice.pdf.blob_id)
    described_class.new.perform(conversa.id, agent.id, apolice.id, pedida_em + 1, [described_class::PASSADAS, 0])
    described_class.new.perform(conversa.id, agent.id, 0, pedida_em)

    expect(notas.size).to eq(3)
    expect(notas).to all(include('Não deu para ler'))
  end

  it 'com um atendente na conversa, ninguém fala por cima' do
    lida!
    conversa.update!(assignee: create(:user, account: account, role: :agent))

    expect { rodar }.not_to have_enqueued_job(described_class)
    expect(falas).to be_empty
  end

  it 'a IA fora do ar tenta mais uma vez e depois passa a conversa para a equipe' do
    lida!
    a_ia_responde('')
    expect { rodar }.to have_enqueued_job(described_class).with(conversa.id, agent.id, apolice.id, pedida_em, [0, 1])
    expect(conversa.reload.bot_handoff_waiting?).to be(false)

    expect { rodar(0, 1) }.not_to have_enqueued_job(described_class)
    expect(conversa.reload.bot_handoff_waiting?).to be(true)
  end
end
