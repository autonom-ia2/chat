require 'rails_helper'

# #3673 — a instrução da voz no GPT-Live cabe no teto: sai primeiro a memória (das mensagens mais antigas), depois o
# maior bloco da base, do fim para o começo. O jeito de falar e os limites ficam.
# #3714 — o teto é contado em tokens, pelo tokenizador do modelo, e não estimado em bytes.
RSpec.describe Autonomia::Agents::Voz::CabeNoLive do
  let(:fixo) { 'Jeito de falar ao telefone. ' * 250 }
  let(:limites) { "# Limites duros\n- Nunca prometa prazo." }

  def partes(dono:, mensagens: [], contexto: nil)
    { base: [limites, dono, '# De onde vêm os fatos'], mensagens: mensagens, contexto: contexto }
  end

  def caber(partes)
    described_class.caber(partes) { |cabem| [*cabem[:base], cabem[:aviso], *cabem[:mensagens], cabem[:contexto], fixo].compact.join("\n\n") }
  end

  # Uma tabela de números: perto de 2 bytes por token, bem menos que a prosa.
  def tabela(linhas)
    Array.new(linhas) do |i|
      "| Plano #{i} | #{10_000 + (i * 7)}-#{i % 10} | R$ #{i % 9}.#{100 + (i % 900)},#{10 + (i % 90)} | #{i % 365} dias |"
    end.join("\n")
  end

  it 'conta pelo tokenizador do modelo, o mesmo do teto do Live' do
    expect(described_class.tokens('Olá, tudo bem? Você atende por telefone.')).to eq(10)
    expect(described_class::TETO_EM_TOKENS).to eq(16_384 - described_class::MARGEM)
  end

  it 'a instrução que cabe passa inteira, sem aviso e sem corte' do
    instrucao, corte = caber(partes(dono: 'Atenda bem.', mensagens: ['Cliente: oi'], contexto: '# Ligações'))

    expect(corte).to be_nil
    expect(instrucao).to include('Atenda bem.', 'Cliente: oi', '# Ligações')
    expect(instrucao).not_to include(described_class::AVISO)
  end

  it 'a prosa de ~60 KB cabe inteira (a estimativa antiga, de 3 bytes por token, a cortava)' do
    dono = 'O cliente que pergunta do plano recebe a explicação com calma e um exemplo. ' * 780

    instrucao, corte = caber(partes(dono: dono))

    expect(dono.bytesize).to be > 16_384 * 3
    expect(corte).to be_nil
    expect(instrucao).to include(dono)
  end

  it 'a tabela de números grande é cortada até caber (a estimativa antiga a deixava passar, e o Live recusava)' do
    dono = tabela(900)

    instrucao, corte = caber(partes(dono: dono))

    expect(dono.bytesize).to be < 16_384 * 3
    expect(described_class.tokens(instrucao)).to be <= described_class::TETO_EM_TOKENS
    expect(corte['bytes_que_sairam'].keys).to eq(['bloco'])
    expect(instrucao).to include('| Plano 0 |', described_class::OMISSAO, described_class::AVISO).and end_with(fixo)
  end

  it 'primeiro saem as mensagens mais antigas; as recentes, a base e o resto ficam' do
    mensagens = Array.new(20) { |i| "Cliente: mensagem #{i} #{'Quero saber o preço do plano para a família. ' * 40}" }
    dono = 'Regra da empresa. ' * 1_700

    instrucao, corte = caber(partes(dono: dono, mensagens: mensagens, contexto: '# Ligações'))

    expect(described_class.tokens(instrucao)).to be <= described_class::TETO_EM_TOKENS
    expect(corte['bytes_que_sairam'].keys).to eq(['mensagens'])
    expect(instrucao).to include('mensagem 19', dono, '# Ligações', described_class::AVISO)
    expect(instrucao).not_to include('mensagem 0 ')
  end

  it 'sem mensagens para tirar, sai a memória e depois o maior bloco da base, do fim; os limites e o jeito de falar ficam' do
    dono = "Regra da empresa. #{'Detalhe do produto. ' * 4_500}"

    instrucao, corte = caber(partes(dono: dono, contexto: '# Ligações'))

    expect(described_class.tokens(instrucao)).to be <= described_class::TETO_EM_TOKENS
    expect(described_class.tokens(instrucao)).to be > described_class::TETO_EM_TOKENS - 200
    expect(corte['bytes_que_sairam'].keys).to eq(%w[contexto bloco])
    expect(instrucao).to start_with(limites).and include("\n\nRegra da empresa. Detalhe", "#{described_class::OMISSAO}\n\n")
    expect(instrucao).to include(described_class::AVISO).and end_with(fixo)
  end

  it 'o corte diz, sem conteúdo, quantos tokens havia e ficaram e quantos bytes saíram de cada parte' do
    mensagens = Array.new(3) { |i| "Cliente: mensagem #{i}" }
    dono = "Regra da empresa. #{'Detalhe do produto. ' * 4_500}"

    _instrucao, corte = caber(partes(dono: dono, mensagens: mensagens, contexto: '# Ligações'))

    expect(corte.keys).to eq(%w[tokens_antes tokens bytes_que_sairam])
    expect(corte['tokens_antes']).to be > described_class::TETO_EM_TOKENS
    expect(corte['tokens']).to be <= described_class::TETO_EM_TOKENS
    expect(corte['bytes_que_sairam']).to include('mensagens' => mensagens.sum(&:bytesize), 'contexto' => '# Ligações'.bytesize)
    expect(corte['bytes_que_sairam']['bloco']).to be > 0
    expect(corte.to_json).not_to include('Detalhe', 'Cliente')
  end

  it 'sem nada mais para tirar, a instrução sai acima do teto e o corte diz isso' do
    fixo_grande = 'Jeito de falar ao telefone. ' * 4_000

    instrucao, corte = described_class.caber(partes(dono: 'Atenda.')) do |cabem|
      [*cabem[:base], cabem[:aviso], fixo_grande].compact.join("\n\n")
    end

    expect(described_class.tokens(instrucao)).to be > described_class::TETO_EM_TOKENS
    expect(corte['tokens']).to be > described_class::TETO_EM_TOKENS
    expect(corte['bytes_que_sairam'].keys).to eq(['bloco'])
  end

  it 'não mexe nas partes de quem chamou' do
    original = partes(dono: 'Regra. ' * 20_000, mensagens: ['Cliente: oi'], contexto: '# Ligações')
    copia = original.deep_dup

    caber(original)

    expect(original).to eq(copia)
  end
end
