require 'rails_helper'

# A reescrita da busca corre junto com o resto do preparo e nunca segura a resposta (#4082, V2).
RSpec.describe Autonomia::Guide::ReescritaAdiantada, :reescrita_da_busca do
  let(:agente) { Autonomia::Agents::Agent.create!(account: create(:account), name: 'Guia', agent_type: 'custom', instruction: 'Você ajuda.') }
  let(:historico) { [{ role: 'user', content: 'meu WhatsApp caiu' }, { role: 'assistant', content: 'Qual caixa?' }] }

  def adiantada(historico: self.historico, **)
    described_class.new(agent: agente, mensagem: 'a de vendas', historico: historico, **)
  end

  it 'procura com a mensagem e com ela reescrita' do
    allow(Autonomia::Agents::RetrievalQuery).to receive(:reescrever).and_return('WhatsApp da caixa de vendas caiu')

    expect(adiantada.perguntas).to eq(['a de vendas', 'WhatsApp da caixa de vendas caiu'])
  end

  it 'não chegou a tempo: a resposta não espera, e a busca segue com a mensagem', :aggregate_failures do
    stub_const("#{described_class}::ESPERA", 0.05)
    solta = Concurrent::Event.new
    allow(Autonomia::Agents::RetrievalQuery).to receive(:reescrever) { solta.wait(5) && 'tarde demais' }

    reescrita = adiantada
    comeco = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    expect(reescrita.perguntas).to eq(['a de vendas'])
    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - comeco).to be < 2
  ensure
    solta&.set
  end

  it 'erro na reescrita não derruba a pergunta' do
    allow(Autonomia::Agents::RetrievalQuery).to receive(:reescrever).and_raise(ActiveRecord::ConnectionTimeoutError)

    expect(adiantada.perguntas).to eq(['a de vendas'])
  end

  it 'a chave é lida antes, fora da thread: a chamada ao modelo não espera conexão do banco', :aggregate_failures do
    chave = { api_key: 'chave-de-teste', api_base: 'https://api.openai.com', source: :system }
    lida_em = nil
    allow(Crm::Ai::CredentialResolver).to receive(:new) do
      lida_em = Thread.current
      instance_double(Crm::Ai::CredentialResolver, resolve: chave)
    end
    allow(Autonomia::Agents::RetrievalQuery).to receive(:reescrever).and_return(nil)

    adiantada.perguntas

    expect(lida_em).to eq(Thread.current)
    expect(Autonomia::Agents::RetrievalQuery).to have_received(:reescrever).with(hash_including(credencial: chave))
  end

  it 'falha ao ler a chave não para o preparo' do
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_raise(ActiveRecord::ConnectionTimeoutError)

    expect(adiantada.perguntas).to eq(['a de vendas'])
  end

  it 'sem conversa antes, não chama o modelo', :aggregate_failures do
    allow(Autonomia::Agents::RetrievalQuery).to receive(:reescrever)

    expect(adiantada(historico: []).perguntas).to eq(['a de vendas'])
    expect(Autonomia::Agents::RetrievalQuery).not_to have_received(:reescrever)
  end

  it 'o consumo da reescrita entra no registro do pedido' do
    registro = Autonomia::Guide::Registro.new
    allow(Autonomia::Agents::RetrievalQuery).to receive(:reescrever) do
      ActiveSupport::Notifications.instrument(Autonomia::Guide::Registro::EVENTO_DE_CUSTO,
                                              feature: 'agente_pergunta_da_busca', model: 'luna', cost: 0.002, tokens: { in: 10, cached: 0, out: 2 })
      nil
    end

    registro.ativo { adiantada(registro: registro).perguntas }

    expect(registro.diagnostico['custo_usd']).to eq(0.002)
  end
end
