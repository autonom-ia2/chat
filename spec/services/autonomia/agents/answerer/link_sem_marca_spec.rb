require 'rails_helper'

# #3237: a busca na web da OpenAI marca os links com `utm_source=openai`; o cliente não deve ver essa marca.
RSpec.describe Autonomia::Agents::Answerer::LinkSemMarca do
  def limpar(texto)
    described_class.limpar(texto)
  end

  it 'tira a marca quando é o único parâmetro, sem deixar o ?' do
    expect(limpar('Veja https://exemplo.com/clima?utm_source=openai agora')).to eq('Veja https://exemplo.com/clima agora')
  end

  it 'mantém os outros parâmetros, na mesma ordem', :aggregate_failures do
    expect(limpar('https://exemplo.com/a?x=1&utm_source=openai&y=2')).to eq('https://exemplo.com/a?x=1&y=2')
    expect(limpar('https://exemplo.com/a?utm_source=openai&y=2')).to eq('https://exemplo.com/a?y=2')
    expect(limpar('https://exemplo.com/a?y=2&utm_source=openai')).to eq('https://exemplo.com/a?y=2')
  end

  it 'transforma o link em markdown no endereço puro e limpo' do
    texto = 'Fonte: [Clima em Bariloche](https://exemplo.com/clima?utm_source=openai) e [outro](https://outro.com/x?a=1&utm_source=openai).'

    expect(limpar(texto)).to eq('Fonte: https://exemplo.com/clima e https://outro.com/x?a=1.')
  end

  it 'pula o link em markdown incompleto e o colchete solto de outra linha, sem engolir texto', :aggregate_failures do
    expect(limpar('veja a](https://a.com/x) e [b](https://b.com/y?utm_source=openai)'))
      .to eq('veja a](https://a.com/x) e https://b.com/y')
    expect(limpar("[nota] texto\nFonte](https://b.com/y?utm_source=openai)")).to eq("[nota] texto\nFonte](https://b.com/y)")
  end

  it 'não leva a pontuação do texto para dentro da URL', :aggregate_failures do
    expect(limpar('Veja (https://exemplo.com/a?utm_source=openai), ok')).to eq('Veja https://exemplo.com/a, ok')
    expect(limpar('Acesse https://exemplo.com/a?utm_source=openai.')).to eq('Acesse https://exemplo.com/a.')
  end

  # #3279: a citação da busca chegava ao WhatsApp como "(https://...)" no fim da frase ou num balão sozinho.
  it 'a citação da busca vira o endereço puro, sem os parênteses', :aggregate_failures do
    citacao = 'Até 12 vezes por ano. ([justos.com.br](https://www.justos.com.br/seguro-anual?utm_source=openai))'

    expect(limpar(citacao)).to eq('Até 12 vezes por ano. https://www.justos.com.br/seguro-anual')
    expect(limpar('(https://atendimento.justos.com.br/hc/pt-br/articles/1-Como)')).to eq('https://atendimento.justos.com.br/hc/pt-br/articles/1-Como')
    expect(limpar('Uma (https://a.com/x) e outra (https://b.com/y).')).to eq('Uma https://a.com/x e outra https://b.com/y.')
  end

  # #3279: no contratado com a busca limitada, a instrução diz onde o link vai; a citação automática some inteira.
  it 'com sem_citacao, a citação da busca some com o espaço antes, e o link escrito pelo agente fica', :aggregate_failures do
    citacao = 'Até 12 vezes por ano. ([justos.com.br](https://www.justos.com.br/seguro-anual?utm_source=openai))'

    expect(described_class.limpar(citacao, sem_citacao: true)).to eq('Até 12 vezes por ano.')
    expect(described_class.limpar('Frase ([a.com](https://a.com/x)). Outra.', sem_citacao: true)).to eq('Frase. Outra.')
    expect(described_class.limpar("Está aqui:\nhttps://www.justos.com.br/x", sem_citacao: true))
      .to eq("Está aqui:\nhttps://www.justos.com.br/x")
    expect(described_class.limpar('Nota [b](https://b.com/y?utm_source=openai) fim', sem_citacao: true)).to eq('Nota https://b.com/y fim')
  end

  # #4184: na resposta sobre o seguro sai só o que a busca na internet trouxe.
  it 'com `:da_busca`, some a citação da busca e fica o link da apólice, da base ou da instrução', :aggregate_failures do
    socorro = "Ligue agora para o SAMU no 192. ([gov.br](https://www.gov.br/samu-192/?utm_source=openai))\n\nO seguro cobre terceiros."
    vistoria = 'Agende a vistoria ([seguradora](https://seguradora.exemplo/vistoria)). Leve o documento.'

    expect(described_class.limpar(socorro, sem_citacao: :da_busca)).to eq("Ligue agora para o SAMU no 192.\n\nO seguro cobre terceiros.")
    expect(described_class.limpar('Ligue 192 ([gov.br](https://www.gov.br/samu?a=1&utm_source=openai)).', sem_citacao: :da_busca)).to eq('Ligue 192.')
    expect(described_class.limpar(vistoria, sem_citacao: :da_busca)).to eq('Agende a vistoria https://seguradora.exemplo/vistoria. Leve o documento.')
    expect(described_class.limpar('Acesse https://seguradora.exemplo/sinistro.', sem_citacao: :da_busca))
      .to eq('Acesse https://seguradora.exemplo/sinistro.')
  end

  it 'com `:da_busca`, a citação sozinha na linha some com a linha, e fica quando é ela a resposta', :aggregate_failures do
    citacao = '([gov.br](https://www.gov.br/samu?utm_source=openai))'
    limpo = ->(texto) { described_class.limpar(texto, sem_citacao: :da_busca) }

    expect(limpo.call("Ligue 192.\n#{citacao}")).to eq('Ligue 192.')
    expect(limpo.call("Ligue 192.\n\n#{citacao}\n\nO seguro cobre terceiros.")).to eq("Ligue 192.\n\nO seguro cobre terceiros.")
    expect(limpo.call("#{citacao}\n\nLigue 192.")).to eq('Ligue 192.')
    expect(limpo.call("O site é este:\n#{citacao}")).to eq("O site é este:\nhttps://www.gov.br/samu")
    expect(limpo.call(citacao)).to eq('https://www.gov.br/samu')
    expect(limpo.call("O site é este:\r\n#{citacao}\r\n")).to eq("O site é este:\r\nhttps://www.gov.br/samu\r\n")
    expect(limpo.call("Ligue 192.\n- #{citacao}")).to eq('Ligue 192.')
    expect(limpo.call("*Site para acionar:*\n#{citacao}")).to eq("*Site para acionar:*\nhttps://www.gov.br/samu")
    expect(limpo.call("*Site para acionar:* #{citacao}")).to eq("*Site para acionar:*\nhttps://www.gov.br/samu")
    expect(limpo.call("O site:\n- #{citacao}\n\nQuer ajuda?")).to eq("O site:\n- https://www.gov.br/samu\n\nQuer ajuda?")
  end

  it 'com `:da_busca`, a lista de endereços que a frase anuncia fica inteira, e a que ninguém anunciou sai inteira', :aggregate_failures do
    um = '([a.com](https://a.com/x?utm_source=openai))'
    dois = '([b.com](https://b.com/y?utm_source=openai))'
    limpo = ->(texto) { described_class.limpar(texto, sem_citacao: :da_busca) }

    expect(limpo.call("Os sites:\n- #{um}\n- #{dois}\n\nQuer ajuda?")).to eq("Os sites:\n- https://a.com/x\n- https://b.com/y\n\nQuer ajuda?")
    expect(limpo.call("Os sites:\n1. #{um}.\n2. #{dois}.")).to eq("Os sites:\n1. https://a.com/x.\n2. https://b.com/y.")
    expect(limpo.call("Os sites:\n1. #{um}\n2) #{dois}")).to eq("Os sites:\n1. https://a.com/x\n2) https://b.com/y")
    expect(limpo.call("Ligue 192.\n1. #{um}\n2. #{dois}\n\nQuer ajuda?")).to eq("Ligue 192.\n\nQuer ajuda?")
  end

  it 'com sem_citacao, a citação que a frase anuncia com dois-pontos vira o link na linha de baixo', :aggregate_failures do
    anunciada = 'Está na central de ajuda da Justos: ([justos.com.br](https://www.justos.com.br/x?utm_source=openai))'

    expect(described_class.limpar(anunciada, sem_citacao: true)).to eq("Está na central de ajuda da Justos:\nhttps://www.justos.com.br/x")
    expect(described_class.limpar("Veja: ([a](https://a.com/x))\n\nQuer seguir?", sem_citacao: true))
      .to eq("Veja:\nhttps://a.com/x\n\nQuer seguir?")
  end

  it 'com sem_citacao, a citação sozinha na linha fica como o endereço puro', :aggregate_failures do
    expect(described_class.limpar("Texto.\n\n([a](https://a.com/x?utm_source=openai))", sem_citacao: true))
      .to eq("Texto.\n\nhttps://a.com/x")
    expect(described_class.limpar('([a](https://a.com/x))', sem_citacao: true)).to eq('https://a.com/x')
    expect(described_class.limpar('Leia em: ([a](https://a.com/x)).', sem_citacao: true)).to eq("Leia em:\nhttps://a.com/x.")
    expect(described_class.limpar("Veja: ([a](https://a.com/x)) \nFim", sem_citacao: true)).to eq("Veja:\nhttps://a.com/x \nFim")
    expect(described_class.limpar("Frase ([a](https://a.com/x))\nOutra", sem_citacao: true)).to eq("Frase\nOutra")
  end

  it 'mantém o parêntese que tem texto além do endereço', :aggregate_failures do
    expect(limpar('Detalhes (veja https://a.com/x) aqui')).to eq('Detalhes (veja https://a.com/x) aqui')
    expect(limpar('Sem fechar (https://a.com/x e segue')).to eq('Sem fechar (https://a.com/x e segue')
    expect(limpar('site(https://a.com/x)texto')).to eq('site(https://a.com/x)texto')
    expect(limpar('veja a](https://a.com/x) fim')).to eq('veja a](https://a.com/x) fim')
    expect(limpar('(https://x.com/Foo_(bar) e mais)')).to eq('(https://x.com/Foo_(bar) e mais)')
    expect(limpar('(https://x.com/Foo_(bar))')).to eq('(https://x.com/Foo_(bar))')
  end

  # #4083: na tela do Guia o link fica com o nome dele, como apareceu enquanto a resposta era escrita.
  it 'com `clicavel`, tira só a marca e deixa o link em markdown', :aggregate_failures do
    texto = "Veja [o guia](https://exemplo.com/a?x=1&utm_source=openai).\n\n- ([site](https://outro.com/b?utm_source=openai))"

    expect(described_class.limpar(texto, clicavel: true))
      .to eq("Veja [o guia](https://exemplo.com/a?x=1).\n\n- ([site](https://outro.com/b))")
    expect(described_class.limpar('Em https://exemplo.com/a?utm_source=openai.', clicavel: true)).to eq('Em https://exemplo.com/a.')
  end

  it 'deixa intacto o texto sem URL', :aggregate_failures do
    expect(limpar('Olá, tudo bem? utm_source=openai fica.')).to eq('Olá, tudo bem? utm_source=openai fica.')
    expect(limpar(nil)).to be_nil
  end

  it 'deixa intacta a URL sem a marca e a de outro utm_source', :aggregate_failures do
    expect(limpar('https://exemplo.com/a?x=1')).to eq('https://exemplo.com/a?x=1')
    expect(limpar('https://exemplo.com/a?utm_source=newsletter&x=1')).to eq('https://exemplo.com/a?utm_source=newsletter&x=1')
    expect(limpar('https://exemplo.com/a?utm_source=openai_x')).to eq('https://exemplo.com/a?utm_source=openai_x')
  end
end
