require 'rails_helper'

# #3727 — a instrução da voz no GPT-Live por orçamento: o fixo da voz nunca sai; a memória do cliente fica à frente das
# mensagens antigas; a instrução só encolhe em último caso, do fim, em fronteira de parágrafo ou de linha. Contado pelo
# tokenizador do modelo (#3714).
RSpec.describe Autonomia::Agents::Voz::Orcamento do
  let(:fixo) { 'Jeito de falar ao telefone. ' * 250 }
  let(:limites) { "# Limites duros\n- Nunca prometa prazo." }

  def partes(dono:, mensagens: [], memoria: [], voz: false)
    { base: [limites, dono, '# De onde vêm os fatos'], mensagens: mensagens, memoria: memoria, voz: voz }
  end

  def caber(partes)
    described_class.caber(partes) do |cabem|
      [*cabem[:base], cabem[:aviso], *cabem[:memoria], cabem[:retomada], *cabem[:mensagens], fixo].compact.join("\n\n")
    end
  end

  # Uma regra por linha, como as instruções reais: perto de 13 tokens cada.
  def regras(quantas, prefixo = 'Regra')
    Array.new(quantas) { |i| "- #{prefixo} #{i}: o cliente que pergunta do plano recebe a explicação com calma." }.join("\n")
  end

  # Uma tabela de números: perto de 2 bytes por token, bem menos que a prosa.
  def tabela(linhas)
    Array.new(linhas) do |i|
      "| Plano #{i} | #{10_000 + (i * 7)}-#{i % 10} | R$ #{i % 9}.#{100 + (i % 900)},#{10 + (i % 90)} | #{i % 365} dias |"
    end.join("\n")
  end

  def mensagens(quantas)
    Array.new(quantas) { |i| "Cliente: mensagem #{i} #{'Quero saber o preço do plano para a família. ' * 40}" }
  end

  # #3759: a retomada (a cotação em andamento e a frase que retoma) sai só depois das mensagens e da memória, antes de a
  # instrução encolher; nem a memória acima do teto a tira antes.
  it 'a retomada é a última a sair, depois das mensagens e da memória, antes de a instrução encolher', :aggregate_failures do
    retomada = "# Cotação em andamento\n#{regras(150, 'Plano')}"
    memoria = [regras(200, 'Antes'), '# Ligações']

    instrucao, = caber(partes(dono: regras(300), mensagens: mensagens(20), memoria: memoria).merge(retomada: retomada))
    expect(described_class.tokens(regras(200, 'Antes'))).to be > described_class::TETO_DA_MEMORIA
    expect(instrucao).to include('# Cotação em andamento', 'mensagem 19')
    expect(instrucao).not_to include('Cliente: mensagem 0 ', 'Antes 0:')

    # Sem mensagens nem memória para tirar, ela sai antes de a instrução do agente perder qualquer linha.
    dono = regras(650)
    apertada, = caber(partes(dono: dono, mensagens: mensagens(5), memoria: ['# Ligações']).merge(retomada: retomada))
    expect(apertada).to include(dono)
    expect(apertada).not_to include('# Cotação em andamento', described_class::OMISSAO)
  end

  it 'o teto é o do Live, menos a margem e a reserva, contado pelo tokenizador do modelo' do
    expect(described_class.tokens('Olá, tudo bem? Você atende por telefone.')).to eq(10)
    expect(described_class::TETO).to eq(16_384 - described_class::MARGEM - described_class::RESERVA)
  end

  it 'a instrução que cabe passa inteira, sem aviso, e o registro diz os tokens de cada seção' do
    instrucao, registro = caber(partes(dono: 'Atenda bem.', mensagens: ['Cliente: oi'], memoria: ['# Ligações']))

    expect(instrucao).to include('Atenda bem.', 'Cliente: oi', '# Ligações')
    expect(instrucao).not_to include(described_class::AVISO)
    expect(registro).to include('origem' => 'crua', 'cabe' => true, 'cabe_no_live' => true,
                                'cortes' => { 'instrucao' => 0, 'memoria' => 0, 'mensagens' => 0 })
    expect(registro['tokens']).to include('mensagens' => described_class.tokens('Cliente: oi'), 'reserva' => described_class::RESERVA,
                                          'total' => described_class.tokens(instrucao))
    expect(registro['tokens'].values_at('instrucao', 'memoria', 'mensagens', 'fixo').sum).to eq(registro['tokens']['total'])
  end

  it 'a instrução curada (voz.md) aparece como curada no registro' do
    _instrucao, registro = caber(partes(dono: 'Atenda bem.', voz: true))

    expect(registro['origem']).to eq('curada')
  end

  it 'a prosa de ~60 KB que cabe vai inteira (a estimativa antiga, de 3 bytes por token, a cortava)' do
    dono = 'O cliente que pergunta do plano recebe a explicação com calma e um exemplo. ' * 720

    instrucao, registro = caber(partes(dono: dono))

    expect(dono.bytesize).to be > 16_384 * 3
    expect(registro['cortes'].values).to all(eq(0))
    expect(instrucao).to include(dono)
  end

  it 'saem primeiro as mensagens mais antigas, inteiras; a memória, a instrução e o resto ficam' do
    dono = regras(500)

    instrucao, registro = caber(partes(dono: dono, mensagens: mensagens(20), memoria: ['# Ligações', 'Pedido: 2 splits']))

    expect(described_class.tokens(instrucao)).to be <= described_class::TETO
    expect(registro['cortes']).to include('instrucao' => 0, 'memoria' => 0)
    expect(registro['cortes']['mensagens']).to be > 0
    expect(instrucao).to include('mensagem 19', dono, '# Ligações', 'Pedido: 2 splits', described_class::AVISO)
    expect(instrucao).not_to include('mensagem 0 ')
  end

  it 'a memória acima do teto dela sai antes das mensagens, da peça menos recente; até o teto, fica à frente delas' do
    antiga = "Antes desta conversa: #{'o cliente teve plano por cinco anos. ' * 300}"
    recente = 'Pedido em aberto: plano para o casal.'
    dono = regras(500)

    instrucao, registro = caber(partes(dono: dono, mensagens: mensagens(20), memoria: [antiga, recente]))

    expect(described_class.tokens(antiga)).to be > described_class::TETO_DA_MEMORIA
    expect(registro['cortes']['memoria']).to eq(described_class.tokens(antiga))
    expect(instrucao).to include(recente, dono).and include('mensagem 19')
    expect(instrucao).not_to include('Antes desta conversa')
  end

  it 'sem mensagens para tirar, sai a memória e depois o fim da instrução, numa fronteira de linha', :aggregate_failures do
    dono = "Regra da empresa.\n#{regras(1_400)}"

    instrucao, registro = caber(partes(dono: dono, memoria: ['# Ligações']))

    expect(described_class.tokens(instrucao)).to be <= described_class::TETO
    expect(described_class.tokens(instrucao)).to be > described_class::TETO - 300
    expect(registro['cortes']['memoria']).to eq(described_class.tokens('# Ligações'))
    expect(registro['cortes']['instrucao']).to be > 0
    expect(instrucao).to start_with(limites).and include("Regra da empresa.\n- Regra 0:", "\n#{described_class::OMISSAO}\n\n")
    expect(instrucao).to include(described_class::AVISO).and end_with(fixo)
    # Nenhuma regra fica pela metade: a linha antes da marca do corte é uma regra inteira.
    expect(instrucao.split("\n#{described_class::OMISSAO}").first.lines.last).to end_with('com calma.')
  end

  it 'a instrução longa em parágrafos é cortada no fim de um parágrafo' do
    paragrafo = "## Seção\n#{regras(8)}"
    dono = Array.new(200) { paragrafo }.join("\n\n")

    instrucao, = caber(partes(dono: dono))

    antes_da_marca = instrucao.split("\n#{described_class::OMISSAO}").first
    expect(antes_da_marca).to end_with(regras(8))
    expect(described_class.tokens(instrucao)).to be <= described_class::TETO
  end

  it 'a tabela de números grande é cortada linha a linha até caber (a estimativa antiga a deixava passar)' do
    instrucao, registro = caber(partes(dono: tabela(900)))

    expect(described_class.tokens(instrucao)).to be <= described_class::TETO
    expect(registro['cortes']['instrucao']).to be > 0
    expect(instrucao).to include('| Plano 0 |', described_class::OMISSAO, described_class::AVISO).and end_with(fixo)
    expect(instrucao.split("\n#{described_class::OMISSAO}").first.lines.last).to end_with('dias |')
  end

  it 'sem nada para tirar, a instrução sai acima do teto e o registro diz isso' do
    fixo_grande = 'Jeito de falar ao telefone. ' * 4_000

    instrucao, registro = described_class.caber({ base: [], mensagens: [], memoria: [] }) do |cabem|
      [*cabem[:base], cabem[:aviso], fixo_grande].compact.join("\n\n")
    end

    expect(instrucao).to eq(fixo_grande)
    expect(registro).to include('cabe' => false, 'cabe_no_live' => false)
    expect(registro['tokens']['total']).to be > described_class::TETO
  end

  it 'o registro não leva texto da instrução nem da conversa' do
    _instrucao, registro = caber(partes(dono: regras(1_400), mensagens: ['Cliente: meu CPF é 123'], memoria: ['Pedido: 2 splits']))

    expect(registro.to_json).not_to include('Regra', 'CPF', 'splits')
  end

  it 'não mexe nas partes de quem chamou' do
    original = partes(dono: regras(2_000), mensagens: ['Cliente: oi'], memoria: ['# Ligações'])
    copia = original.deep_dup

    caber(original)

    expect(original).to eq(copia)
  end
end
