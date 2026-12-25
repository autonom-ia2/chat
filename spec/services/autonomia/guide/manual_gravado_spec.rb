require 'rails_helper'

# #4082: cada explicação do manual leva uma linha curta (título e falas) que só serve para achar. A busca devolve a
# explicação inteira no lugar dela.
RSpec.describe Autonomia::Guide::ManualGravado do
  let(:conta) { create(:account) }
  let(:agente) do
    Autonomia::Agents::Agent.create!(account: conta, name: 'Guia', agent_type: 'custom', status: :active, instruction: 'Ajude.')
  end
  let(:embedder) { instance_double(Autonomia::Agents::EmbeddingService) }
  let(:grande) { Autonomia::Agents::Config.embedding_large? }
  let(:dimensao) { grande ? 3072 : 1536 }
  let(:perto) { Array.new(dimensao, 0.01) }
  # cosseno ~0,43 com `perto`: distância ~0,57, dentro do teto de 0,75
  let(:longe) { Array.new(dimensao) { |indice| indice < dimensao * 0.716 ? 0.01 : -0.01 } }
  let(:macros) { "### Criar macros\n- intent: Como crio uma macro?; Como executo varias acoes?\n- passos: 1. Abra Macros." }
  let(:cotacao) { "### Ver a cotação\n- intent: Onde vejo a cotação?\n- depende_de: cotacao\n- passos: 1. Abra Cotação." }
  let(:conta_nova) { "### Trocar de conta\n- intent: Como troco de conta?\n- passos: 1. Clique no nome." }
  let(:manual) { described_class.new(account: conta, agent: agente) }

  before do
    allow(embedder).to receive(:embed_batch) { |textos, **| textos.map { longe } }
    allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(embedder)
  end

  def gravadas
    agente.knowledge_entries.order(:chunk_index)
  end

  it 'grava as explicações como estão no manual e, depois delas, a linha curta de cada uma', :aggregate_failures do
    manual.garantir([macros, conta_nova])

    expect(gravadas.pluck(:content)).to eq(
      [macros, conta_nova, "Criar macros\nComo crio uma macro?; Como executo varias acoes?", "Trocar de conta\nComo troco de conta?"]
    )
    expect(gravadas.map { |trecho| trecho.metadata['trecho_da_secao'] }).to eq([nil, nil, 0, 1])
    expect(agente.knowledge_entries.do_material.count).to eq(2)
  end

  it 'manda cada explicação com a linha dela, sem aumentar o número de idas à IA', :aggregate_failures do
    manual.garantir([macros, conta_nova])

    expect(embedder).to have_received(:embed_batch).once.with(
      [macros, a_string_starting_with("Criar macros\n"), conta_nova, a_string_starting_with("Trocar de conta\n")],
      por_lote: Autonomia::Agents::EmbeddingService::EMBED_BATCH_SIZE * 3
    )
  end

  describe 'com os pedidos de gente comum' do
    let(:com_pedidos) { "#{conta_nova}\n- falas: passo pra outra empresa; mudar de loja" }
    let(:cotacao_com_pedidos) { "#{cotacao}\n- falas: quanto fica o seguro" }

    # Os pedidos só servem para achar: o modelo lê a explicação como ela é no manual.
    it 'grava os pedidos em outra linha, e nunca na explicação que o modelo lê', :aggregate_failures do
      manual.garantir([macros, com_pedidos])

      expect(gravadas.pluck(:content)).to eq(
        [macros, conta_nova, "Criar macros\nComo crio uma macro?; Como executo varias acoes?", "Trocar de conta\nComo troco de conta?",
         "Trocar de conta\npasso pra outra empresa; mudar de loja"]
      )
      expect(gravadas.map { |trecho| trecho.metadata['trecho_da_secao'] }).to eq([nil, nil, 0, 1, 1])
      expect(gravadas.pluck(:chunk_index)).to eq([0, 1, 2, 3, 5])
    end

    it 'a busca acha pelo pedido e devolve a explicação inteira', :aggregate_failures do
      allow(embedder).to receive(:embed_batch) { |textos, **| textos.map { |texto| texto.include?('mudar de loja') ? perto : longe } }
      allow(embedder).to receive(:embed).and_return(perto)
      conta.enable_features!('rag_busca_hibrida')
      manual.garantir([macros, com_pedidos])

      achados = Autonomia::Agents::Retriever.new(agent: agente.reload).retrieve('quero ir pra outra loja minha')

      expect(achados.map(&:content)).to eq([conta_nova, macros])
      expect(achados.first.neighbor_distance.to_f).to be < 0.01
    end

    it 'sai junto com a explicação do que a instalação desligou', :aggregate_failures do
      allow(Autonomia::Guide::FluxosLigados).to receive(:ligado?) { |fluxo| fluxo.exclude?('depende_de') }
      manual.garantir([macros, cotacao_com_pedidos])

      expect(manual.tirar_desligados).to eq(3)
      expect(gravadas.pluck(:content).join).not_to include('seguro')
    end
  end

  it 'não refaz o manual que já está gravado, e refaz o que foi gravado sem as linhas', :aggregate_failures do
    2.times { described_class.new(account: conta, agent: agente).garantir([macros]) }
    expect(embedder).to have_received(:embed_batch).once

    agente.knowledge_entries.where("metadata->>'material_type' = 'item'").delete_all
    described_class.new(account: conta, agent: agente).garantir([macros])
    expect(embedder).to have_received(:embed_batch).twice
    expect(gravadas.count).to eq(2)
  end

  it 'tira a linha junto com a explicação do que a instalação desligou', :aggregate_failures do
    allow(Autonomia::Guide::FluxosLigados).to receive(:ligado?) { |fluxo| fluxo.exclude?('depende_de') }
    manual.garantir([macros, cotacao, conta_nova])
    expect(gravadas.pluck(:content)).to include("Ver a cotação\nOnde vejo a cotação?\n- depende_de: cotacao")

    expect(manual.tirar_desligados).to eq(2)
    expect(gravadas.pluck(:content).join).not_to include('cotação')
    expect(gravadas.count).to eq(4)
  end

  # A pergunta está perto da linha e longe da explicação inteira: é ela, uma vez só, que chega ao modelo.
  it 'a busca acha pela linha e devolve a explicação inteira', :aggregate_failures do
    allow(embedder).to receive(:embed_batch) { |textos, **| textos.map { |texto| texto.start_with?('Trocar de conta') ? perto : longe } }
    allow(embedder).to receive(:embed).and_return(perto)
    conta.enable_features!('rag_busca_hibrida')
    manual.garantir([macros, conta_nova])

    achados = Autonomia::Agents::Retriever.new(agent: agente.reload).retrieve('tenho 2 empresas, como passo de uma pra outra')

    expect(achados.map(&:content)).to eq([conta_nova, macros])
    expect(achados.first.neighbor_distance.to_f).to be < 0.01
  end
end
