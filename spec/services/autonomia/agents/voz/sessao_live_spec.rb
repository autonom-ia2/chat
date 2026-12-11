require 'rails_helper'

# #3659 — a sessão do GPT-Live: as duas vozes de português, o sotaque e o que muda na instrução.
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

  # #3673 — o Live recusa o acréscimo acima de 500 tokens: o que o cliente manda vai em partes, cada uma com o aviso de
  # que é dado.
  it 'o que o cliente manda no WhatsApp vai inteiro, em partes que cabem no acréscimo do Live' do
    texto = (['ação'] * 900).join(' ')

    partes = described_class.chegou({ content: [{ type: 'input_text', text: texto }] })

    expect(partes.size).to eq(6)
    expect(partes.pluck(:type).uniq).to eq(['session.thinking.append'])
    expect(partes.first[:content]).to start_with("#{format(described_class::PARTE, parte: 1, total: 6)}ação")
    expect(partes.first[:content]).to include('só fique sabendo, não fale nada por causa disto')
    expect(partes.pluck(:content)).to all(satisfy { |parte| parte.size <= described_class::MAX_DO_ACRESCIMO })
    expect(partes.sum { |parte| parte[:content].scan('ação').size }).to eq(900)
  end

  it 'o texto curto vai numa mensagem só, sem cabeçalho de parte' do
    expect(described_class.chegou({ content: [{ type: 'input_text', text: 'segue o endereço' }] }))
      .to eq([{ type: 'session.thinking.append', delegation_id: nil, content: 'segue o endereço' }])
  end

  it 'a palavra maior que uma parte (um link) vai em partes seguidas, sem espaço no meio e sem passar do limite' do
    link = "https://exemplo.invalid/#{'a' * 3_000}"

    partes = described_class.chegou({ content: [{ type: 'input_text', text: "veja #{link} obrigado" }] })
    textos = partes.map { |parte| parte[:content].split(') ', 2).last }

    expect(partes.pluck(:content)).to all(satisfy { |parte| parte.size <= described_class::MAX_DO_ACRESCIMO })
    expect(textos.first).to eq('veja')
    expect(textos[1..-2].join).to eq(link)
    expect(textos.last).to eq('obrigado')
  end

  it 'o sotaque padrão é o paulistano, e a voz feminina pode escolher outro' do
    sotaque = Autonomia::Agents::Voz::Sotaque

    expect(sotaque.para(agente({}))).to include('uma atendente', 'São Paulo')
    expect(sotaque.para(agente('accent' => 'recife'))).to include('Recife')
    expect(sotaque.para(agente('accent' => 'recife'))).not_to include('São Paulo')
    expect(sotaque.para(agente('accent' => 'não existe'))).to eq(sotaque.para(agente({})))
  end

  it 'na voz masculina o sotaque escolhido não vale: fica o paulistano' do
    sotaque = Autonomia::Agents::Voz::Sotaque

    masculina = sotaque.para(agente('voice' => 'masculina', 'accent' => 'recife'))

    expect(masculina).to include(sotaque::JEITO_MASCULINO, 'São Paulo')
    expect(masculina).not_to include('Recife')
  end

  it 'a instrução que grava a saudação leva o nome e o sotaque do agente, e nada de se anunciar como IA' do
    instrucao = Autonomia::Agents::Voz::Instrucao.da_saudacao(agente('accent' => 'salvador'))

    expect(instrucao).to include('Você é Bia', 'Salvador')
    expect(instrucao).not_to include('assistente virtual')
  end

  it 'a instrução do modelo de voz ganha quem faz as ferramentas e o sotaque, depois da instrução da ligação' do
    instrucao = Autonomia::Agents::Voz::Instrucao.do_live('Você é a Bia.', agente('accent' => 'salvador'))

    expect(instrucao).to start_with('Você é a Bia.').and include('Você não executa ferramentas', 'Salvador')
  end

  it 'a instrução do backend das ferramentas traz a instrução inteira da agente' do
    expect(Autonomia::Agents::Voz::Instrucao.do_apoio('Você é a Bia.')).to end_with("# Instruções da atendente\nVocê é a Bia.")
  end
end
