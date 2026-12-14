require 'rails_helper'

# #3734 V1: as regras de fala da plataforma (P1 a P7) moram num lugar só. O texto, a voz e o Construtor de texto leem
# dali, e nenhum deles guarda cópia própria da identidade.
RSpec.describe Autonomia::Agents::RegrasDaPlataforma do
  it 'tem as sete regras, cada uma com texto' do
    expect(described_class::NA_LIGACAO.keys).to eq(%w[P1 P2 P3 P4 P5 P6 P7])
    expect(described_class::NA_LIGACAO.values).to all(be_present)
  end

  it 'o jeito de falar ao telefone traz as sete' do
    expect(Autonomia::Agents::Voz::Instrucao::BLOCO).to include(*described_class::NA_LIGACAO.values)
  end

  it 'o Construtor de texto embute a mesma identidade na persona' do
    expect(Autonomia::Agents::Builder::MOTHER_INSTRUCTION.squish).to include(described_class::IDENTIDADE.squish)
  end

  describe 'o formato da resposta escrita' do
    let(:account) { create(:account) }
    let(:agent) do
      Autonomia::Agents::Agent.create!(account: account, name: 'Bot', agent_type: 'support', status: :active, enabled: true,
                                       instruction: 'Atenda o cliente.')
    end

    before { allow(Autonomia::Agents::Config).to receive(:prompt_v2_enabled?).and_return(true) }

    it 'traz a identidade e o sigilo da mesma fonte' do
      instrucoes = Autonomia::Agents::PromptBuilder.new(agent: agent, query: 'oi', history: [], snippets: []).instructions
      expect(instrucoes).to include("- IDENTIDADE: #{described_class::IDENTIDADE} #{described_class::SIGILO}")
    end
  end

  it 'nenhum outro arquivo guarda cópia da identidade' do
    trecho = 'Nunca diga que é "IA", "robô", "assistente virtual"'
    arquivos = Dir.glob(Rails.root.join('{app,enterprise/app,config/agentes_por_pacote}/**/*.{rb,md}'))
    copias = arquivos.reject { |f| f.end_with?('regras_da_plataforma.rb') }.select { |f| File.read(f).include?(trecho) }
    expect(copias).to be_empty
  end
end
