require 'rails_helper'

# #3659 — a sessão do GPT-Live: as duas vozes de português e o que muda na instrução. O sotaque: sotaque_spec.rb.
RSpec.describe Autonomia::Agents::Voz::SessaoLive do
  def agente(config)
    Struct.new(:name, :config).new('Bia', config)
  end

  it 'a voz segue o gênero gravado no agente; sem ele, feminina' do
    expect(described_class.voz(agente('voice' => 'masculina'))).to eq('tempo')
    expect(described_class.voz(agente('voice' => 'feminina'))).to eq('bossa')
    expect(described_class.voz(agente({}))).to eq('bossa')
  end

  it 'a orientação no meio da ligação respeita o limite de tamanho do Live' do
    expect(described_class.orientar('a' * 5_000)[:content].size).to eq(described_class::MAX_DO_ACRESCIMO)
  end

  it 'a instrução que grava a saudação leva o nome do agente e o sotaque da ligação, e nada de se anunciar como IA' do
    instrucao = Autonomia::Agents::Voz::Instrucao.da_saudacao(agente({}), '# Jeito de falar de Salvador')

    expect(instrucao).to start_with('Você é Bia').and end_with('# Jeito de falar de Salvador')
    expect(instrucao).not_to include('assistente virtual')
  end

  it 'a instrução do modelo de voz ganha quem faz as ferramentas e o sotaque da ligação, depois da instrução da ligação' do
    instrucao = Autonomia::Agents::Voz::Instrucao.do_live('Você é a Bia.', '# Jeito de falar de Salvador')

    expect(instrucao).to start_with('Você é a Bia.').and include('Você não executa ferramentas').and end_with('# Jeito de falar de Salvador')
  end

  it 'a instrução do backend das ferramentas traz a instrução inteira da agente' do
    expect(Autonomia::Agents::Voz::Instrucao.do_apoio('Você é a Bia.')).to end_with("# Instruções da atendente\nVocê é a Bia.")
  end
end
