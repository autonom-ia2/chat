require 'rails_helper'

# #3824 PR 1: o leitor da memória sob demanda só aponta números; o modelo é dublado.
RSpec.describe Autonomia::Agents::HistoricoDoCliente::Leitor do
  let(:account) { create(:account) }
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }
  # O que foi mandado ao modelo na última chamada.
  let(:enviado) { {} }
  let(:itens) do
    ['Bom dia', 'O trimestral sai por R$ 1.290', 'Obrigado'].each_with_index.map do |texto, n|
      Autonomia::Agents::HistoricoDoCliente::Item.new(id: n + 10, conversation_id: 1, momento: '01/12/2026 10:00',
                                                      onde: 'WhatsApp, esta conversa', quem: 'Cliente', texto: texto)
    end
  end

  before do
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: 'chave'))
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
  end

  def responde(numeros)
    allow(cliente).to receive(:create) do |**argumentos|
      enviado.replace(argumentos)
      { text: { numeros: numeros }.to_json }
    end
  end

  def achar = described_class.new(account: account).achar('qual o valor do trimestral', itens)

  it 'manda o histórico numerado ao modelo pequeno, com prazo de 3 s e sem nova tentativa, e devolve só posições válidas' do
    responde([2, 99, 1, 2, 0])

    expect(achar).to eq([1, 0])
    expect(Crm::Ai::ResponsesClient).to have_received(:new)
      .with(hash_including(feature: 'agente_historico', account: account, max_retries: 0, log_so_tipo_e_status: true))
    expect(enviado).to include(model: 'gpt-6-luna', timeout: 3, total_timeout: 3, schema: described_class::SCHEMA)
    entrada = JSON.parse(enviado[:input])
    expect(entrada['pergunta']).to eq('qual o valor do trimestral')
    expect(entrada['mensagens'][1]).to include('numero' => 2, 'texto' => 'O trimestral sai por R$ 1.290', 'quem' => 'Cliente')
    expect(Crm::Reports::AiUsage.resource_for_feature(described_class::FEATURE)).to eq('Memória do cliente')
  end

  it 'nenhuma mensagem responde: lista vazia' do
    responde([])

    expect(achar).to eq([])
  end

  it 'tempo esgotado, erro, resposta fora do formato e conta sem chave viram Falhou, com o motivo' do
    allow(cliente).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error.new('x', rede: true, tempo_esgotado: true))
    expect { achar }.to raise_error(described_class::Falhou, 'prazo')

    allow(cliente).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error.new('x', status: 500))
    expect { achar }.to raise_error(described_class::Falhou, 'erro')

    allow(cliente).to receive(:create).and_return(text: 'não é json')
    expect { achar }.to raise_error(described_class::Falhou, 'fora_do_formato')

    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: nil))
    expect { achar }.to raise_error(described_class::Falhou, 'sem_credencial')
  end
end
