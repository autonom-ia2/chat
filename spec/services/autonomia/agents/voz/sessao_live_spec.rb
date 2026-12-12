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

  def tokens(texto)
    Autonomia::Agents::OrcamentoDeContexto.tokens(texto)
  end

  it 'a orientação no meio da ligação respeita o limite de tokens do Live, cortada no fim' do
    orientacao = described_class.orientar('regra da empresa ' * 2_000)[:content]

    expect(tokens(orientacao)).to be <= 500
    expect(orientacao).to start_with('regra da empresa').and end_with('…')
    expect(described_class.orientar('fale com calma')[:content]).to eq('fale com calma')
  end

  it 'o corte do acréscimo nunca parte um emoji ao meio' do
    saudacao = described_class.contexto("Oi! #{'😀🎉🙏🏽' * 400}")[:content]

    expect(saudacao).to be_valid_encoding
    expect(tokens(saudacao)).to be <= 500
    expect(saudacao).to end_with('…')
  end

  # #3673 — o Live recusa o acréscimo acima de 500 tokens: o que o cliente manda vai em partes, cada uma com o aviso de
  # que é dado.
  it 'o que o cliente manda no WhatsApp vai inteiro, em partes que cabem no acréscimo do Live' do
    texto = (['ação'] * 900).join(' ')

    partes = described_class.chegou({ content: [{ type: 'input_text', text: texto }] })

    expect(partes.size).to be > 1
    expect(partes.pluck(:type).uniq).to eq(['session.thinking.append'])
    expect(partes.first[:content]).to start_with("#{format(described_class::PARTE, parte: 1, total: partes.size)}ação")
    expect(partes.first[:content]).to include('só fique sabendo, não fale nada por causa disto')
    expect(partes.pluck(:content)).to all(satisfy { |parte| tokens(parte) <= 500 })
    expect(partes.sum { |parte| parte[:content].scan('ação').size }).to eq(900)
  end

  # Tabela colada (barras e números) dá mais de um token a cada dois bytes: 1.050 bytes passavam de 500 tokens.
  it 'a tabela colada no WhatsApp vai inteira, em partes que o Live aceita' do
    tabela = (1..80).map { |i| "| #{i} | #{i * 37} | R$ #{i * 1234},#{i % 100} | #{(i * 7) % 31}/12 |" }.join("\n")

    partes = described_class.chegou({ content: [{ type: 'input_text', text: tabela }] })
    textos = partes.map { |parte| parte[:content].split(') ', 2).last }

    expect(partes.pluck(:content)).to all(satisfy { |parte| tokens(parte) <= 500 })
    expect(textos.join(' ')).to eq(tabela.split.join(' '))
  end

  it 'o aviso do sistema em partes não é atribuído ao cliente' do
    aviso = { role: 'system', content: [{ type: 'input_text', text: (1..400).map { |i| "#{i * 7}: R$ #{i * 13}," }.join(' ') }] }

    partes = described_class.chegou(aviso)

    expect(partes.size).to be > 1
    expect(partes.first[:content]).to start_with(format(described_class::PARTE_DO_SISTEMA, parte: 1, total: partes.size))
    expect(partes.pluck(:content).join).not_to include('do que o cliente mandou')
  end

  it 'o texto curto vai numa mensagem só, sem cabeçalho de parte' do
    expect(described_class.chegou({ content: [{ type: 'input_text', text: 'segue o endereço' }] }))
      .to eq([{ type: 'session.thinking.append', delegation_id: nil, content: 'segue o endereço' }])
  end

  it 'a palavra maior que uma parte (um link) vai em partes seguidas, sem espaço no meio e sem passar do limite' do
    # Letras e números variados: uma sequência de "a" vira poucos tokens e caberia numa parte só.
    link = "https://exemplo.invalid/#{Array.new(1_500) { |i| (i * 7_919 % 1_296).to_s(36) }.join}"

    partes = described_class.chegou({ content: [{ type: 'input_text', text: "veja #{link} obrigado" }] })
    textos = partes.map { |parte| parte[:content].split(') ', 2).last }

    expect(partes.pluck(:content)).to all(satisfy { |parte| tokens(parte) <= 500 })
    expect(textos.first).to eq('veja')
    expect(textos[1..-2].join).to eq(link)
    expect(textos.last).to eq('obrigado')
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
    allow(Autonomia::Agents::Voz::Instrucao).to receive(:juntar).and_return('Você é a Bia.')

    expect(Autonomia::Agents::Voz::Instrucao.do_apoio({ voz: false })).to end_with("# Instruções da atendente\nVocê é a Bia.")
  end
end
