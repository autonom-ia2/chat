require 'rails_helper'

# #3673 — a instrução da voz no GPT-Live cabe no teto: sai primeiro a memória (das mensagens mais antigas), depois o
# maior bloco da base, do fim para o começo. O jeito de falar e os limites ficam.
RSpec.describe Autonomia::Agents::Voz::CabeNoLive do
  let(:fixo) { 'Jeito de falar ao telefone. ' * 250 }
  let(:limites) { "# Limites duros\n- Nunca prometa prazo." }

  def partes(dono:, mensagens: [], contexto: nil)
    { base: [limites, dono, '# De onde vêm os fatos'], mensagens: mensagens, contexto: contexto }
  end

  def caber(partes)
    described_class.caber(partes) { |cabem| [*cabem[:base], cabem[:aviso], *cabem[:mensagens], cabem[:contexto], fixo].compact.join("\n\n") }
  end

  it 'a instrução que cabe passa inteira, sem aviso' do
    instrucao, cortes = caber(partes(dono: 'Atenda bem.', mensagens: ['Cliente: oi'], contexto: '# Ligações'))

    expect(cortes).to be_empty
    expect(instrucao).to include('Atenda bem.', 'Cliente: oi', '# Ligações')
    expect(instrucao).not_to include(described_class::AVISO)
  end

  it 'primeiro saem as mensagens mais antigas; as recentes, a base e o resto ficam' do
    mensagens = Array.new(20) { |i| "Cliente: mensagem #{i} #{'x' * 2_000}" }
    dono = 'Regra da empresa. ' * 1_700

    instrucao, cortes = caber(partes(dono: dono, mensagens: mensagens, contexto: '# Ligações'))

    expect(instrucao.bytesize).to be <= described_class::TETO
    expect(cortes.uniq).to eq([:mensagem])
    expect(instrucao).to include('mensagem 19', dono, '# Ligações', described_class::AVISO)
    expect(instrucao).not_to include('mensagem 0 ')
  end

  it 'sem memória para tirar, o maior bloco da base é cortado do fim; os limites e o jeito de falar ficam' do
    dono = "Regra da empresa. #{'Detalhe do produto. ' * 4_500}"

    instrucao, cortes = caber(partes(dono: dono, contexto: '# Ligações'))

    expect(instrucao.bytesize).to be <= described_class::TETO
    expect(cortes).to eq(%i[contexto bloco])
    expect(instrucao).to start_with(limites).and include("\n\nRegra da empresa. Detalhe", "#{described_class::OMISSAO}\n\n")
    expect(instrucao).to include(described_class::AVISO).and end_with(fixo)
  end

  it 'não mexe nas partes de quem chamou' do
    original = partes(dono: 'Regra. ' * 10_000, mensagens: ['Cliente: oi'])
    copia = original.deep_dup

    caber(original)

    expect(original).to eq(copia)
  end
end
