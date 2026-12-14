require 'rails_helper'

# AVALIAÇÃO PAGA DO LEITOR DA MEMÓRIA SOB DEMANDA (#3824, cena 11 do plano), DESLIGADA POR PADRÃO. Roda só com
# `AUTONOMIA_EVAL_PAGO=1`, `HISTORICO_EVAL=1` e `OPENAI_API_KEY`. Teto desta cena: US$ 0,50 (o eval inteiro do #3824 tem
# US$ 2, aprovado pelo Rodrigo em 13/12/2026); para ao passar dele.
#
# Um histórico fictício longo (~13 mil caracteres, dentro do perfil medido em conversa real), com vários preços e datas
# parecidos, e 12 perguntas escritas com OUTRAS palavras ("convênio médico" para "plano de saúde", "guincho" para
# "reboque"). Para cada uma, o leitor (3 rodadas, com o prazo de produção) e a busca por palavra sozinha apontam até 5
# mensagens. Acerta quem traz a mensagem certa no trecho que volta ao agente (ela ou uma vizinha de até 2 de distância);
# "direto" conta só a própria mensagem. Também o tempo do leitor (p50, p90) e quantas vezes passou do prazo.
# `HISTORICO_EVAL_EFFORT=low` mede o leitor com raciocínio baixo; `HISTORICO_EVAL_SAIDA=<arquivo>` grava o JSON.
module AvaliacaoDoLeitor
  TETO_USD = 0.5
  REPETICOES = 3
  ALVOS = {
    'Para o Onix 2022 a cotação básica do seguro ficou em R$ 2.140 por ano.' =>
      'qual era aquele valor anual da proteção do veículo, a mais simples?',
    'O plano de saúde familiar Ouro sai por R$ 1.680 por mês para os 4.' =>
      'quanto dava a mensalidade daquele convênio médico mais completo pra família?',
    'Pode ser no boleto com vencimento no dia 10 ou no cartão em até 12x.' => 'de que jeitos eu podia quitar?',
    'Marcado: quinta-feira, dia 18, às 15h, na loja do Centro, com o Paulo.' => 'que dia ficou agendado eu ir aí assinar?',
    'Minha filha tem 7 anos e meu filho tem 12.' => 'eu já te falei a idade das crianças?',
    'A franquia do seguro do carro é de R$ 3.500.' => 'quanto eu teria que desembolsar se batesse e acionasse?',
    'A carência para consultas é de 30 dias; para parto, 300 dias.' => 'quanto tempo de espera até poder usar as consultas?',
    'Fechando os dois até o fim do mês, você ganha 10% de desconto.' => 'tinha alguma vantagem se eu levasse tudo junto?',
    'Prefiro que me liguem depois das 18h, de dia estou no trabalho.' => 'qual o melhor horário que eu disse para me procurarem?',
    'O reboque cobre até 400 km.' => 'até que distância o guincho atendia?',
    'O carro dorme na garagem fechada do prédio.' => 'eu contei onde o automóvel fica à noite?',
    'A apólice anterior era da seguradora Horizonte, com bônus classe 5.' => 'de qual empresa era a minha proteção antiga?'
  }.freeze
  DO_CLIENTE = ['Minha filha tem 7 anos e meu filho tem 12.', 'Prefiro que me liguem depois das 18h, de dia estou no trabalho.',
                'O carro dorme na garagem fechada do prédio.'].freeze
  # Conversa em volta: outros preços, outras datas, outros assuntos, como num histórico real.
  OUTRAS = [
    ['Cliente', 'Bom dia, tudo bem?'], ['Você', 'Bom dia! Tudo ótimo, em que posso ajudar hoje?'],
    ['Você', 'A taxa de emissão da apólice é de R$ 45, cobrada uma vez só.'], ['Cliente', 'Entendi, obrigado.'],
    ['Você', 'A vistoria prévia custa R$ 120 e pode ser feita no seu endereço.'],
    ['Você', 'O seguro residencial básico sai por R$ 38 por mês.'], ['Cliente', 'Vou pensar no residencial depois.'],
    ['Você', 'O plano Prata fica R$ 1.240 por mês, com coparticipação de 30%.'],
    ['Você', 'Com cobertura completa e carro reserva por 15 dias, o seguro do carro fica R$ 2.890 por ano.'],
    ['Cliente', 'Meu marido também vai querer ver isso com calma.'], ['Você', 'Claro, fique à vontade para conversar com ele.'],
    ['Você', 'A vistoria ficou para segunda, dia 15, às 9h, no seu prédio.'], ['Cliente', 'Pode ser, eu deixo a chave na portaria.'],
    ['Você', 'O seguro de vida individual começa em R$ 29 por mês.'], ['Cliente', 'Não tenho interesse no de vida agora.'],
    ['Você', 'A rede credenciada do plano inclui os hospitais da região central.'],
    ['Cliente', 'Vocês atendem sábado?'], ['Você', 'Sábado atendemos das 9h às 13h.'],
    ['Você', 'O documento que falta é a CNH do condutor principal.'], ['Cliente', 'Mando a foto da CNH mais tarde.'],
    ['Você', 'Recebi a foto, obrigado!'], ['Cliente', 'Qualquer coisa te chamo aqui.'],
    ['Você', 'O seguro viagem para a Europa sai R$ 190 por 10 dias.'], ['Cliente', 'Por enquanto não vou viajar.'],
    ['Você', 'O vidro e os faróis estão cobertos no plano completo.'], ['Cliente', 'Ah, isso é bom saber.'],
    ['Você', 'A assistência 24h inclui chaveiro e troca de pneu.'], ['Cliente', 'Perfeito.'],
    ['Você', 'O pagamento da primeira parcela vence 5 dias depois da emissão.'], ['Cliente', 'Combinado então.']
  ].freeze

  module_function

  # Os itens em ordem do tempo (cada alvo no meio de várias outras) e a posição de cada alvo.
  def historico
    falas = []
    posicoes = {}
    ALVOS.each_key.with_index do |alvo, n|
      falas.concat(outras(n * 4, 4))
      posicoes[alvo] = falas.size
      falas << [DO_CLIENTE.include?(alvo) ? 'Cliente' : 'Você', alvo]
      falas.concat(outras((n * 7) + 3, 6))
    end
    falas += OUTRAS * 4
    [falas.each_with_index.map { |(quem, texto), n| item(quem, texto, n) }, posicoes]
  end

  def outras(inicio, quantas) = (inicio...(inicio + quantas)).map { |n| OUTRAS[n % OUTRAS.size] }

  # Três mensagens por dia, a partir de 01/09/2026.
  def item(quem, texto, numero)
    Autonomia::Agents::HistoricoDoCliente::Item.new(id: numero, conversation_id: 1, quem: quem, texto: texto,
                                                    momento: (Date.new(2026, 9, 1) + (numero / 3)).strftime('%d/%m/%Y 10:00'),
                                                    onde: 'WhatsApp, esta conversa')
  end

  def acertou?(achados, posicao, distancia)
    achados.any? { |achado| (achado - posicao).abs <= distancia }
  end

  def percentil(valores, fracao)
    ordenados = valores.sort
    ordenados[[(ordenados.size * fracao).ceil - 1, 0].max]
  end
end

RSpec.describe Autonomia::Agents::HistoricoDoCliente::Leitor do
  let(:conta) { create(:account) }

  # Paga e fora da CI: só aqui o leitor fala com a OpenAI de verdade (como nos outros evals pagos).
  around do |example|
    WebMock.allow_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  def custo_ate_agora = Crm::AiUsageEvent.where(account_id: conta.id).sum(:cost_estimate).to_f

  def teto = ENV.fetch('HISTORICO_EVAL_TETO_USD', AvaliacaoDoLeitor::TETO_USD).to_f

  def medir_leitor(pergunta, itens)
    inicio = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    achados = described_class.new(account: conta).achar(pergunta, itens)
    [achados, nil, Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio]
  rescue described_class::Falhou => e
    [[], e.message, Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio]
  end

  it 'o leitor acha a mensagem certa melhor que a palavra sozinha, dentro do prazo' do
    ligada = ENV['AUTONOMIA_EVAL_PAGO'] == '1' && ENV['HISTORICO_EVAL'] == '1' && ENV['OPENAI_API_KEY'].present?
    skip 'avaliação paga: rode com AUTONOMIA_EVAL_PAGO=1, HISTORICO_EVAL=1 e OPENAI_API_KEY' unless ligada

    InstallationConfig.where(name: 'CAPTAIN_OPEN_AI_API_KEY').destroy_all
    InstallationConfig.create!(name: 'CAPTAIN_OPEN_AI_API_KEY', value: ENV.fetch('OPENAI_API_KEY'))
    stub_const("#{described_class}::EFFORT", ENV.fetch('HISTORICO_EVAL_EFFORT', described_class::EFFORT))
    itens, posicoes = AvaliacaoDoLeitor.historico
    textos = itens.map(&:texto)
    linhas = []
    AvaliacaoDoLeitor::ALVOS.each do |alvo, pergunta|
      posicao = posicoes.fetch(alvo)
      palavra = Autonomia::Agents::HistoricoDoCliente::Palavra.ranquear(textos, pergunta).first(5)
      AvaliacaoDoLeitor::REPETICOES.times do
        break if custo_ate_agora >= teto

        achados, caiu, segundos = medir_leitor(pergunta, itens)
        linhas << { pergunta: pergunta, leitor: AvaliacaoDoLeitor.acertou?(achados, posicao, 2),
                    leitor_direto: achados.include?(posicao), caiu: caiu, segundos: segundos.round(2),
                    palavra: AvaliacaoDoLeitor.acertou?(palavra, posicao, 2), palavra_direto: palavra.include?(posicao) }
      end
    end

    tempos = linhas.pluck(:segundos)
    resumo = { caracteres: textos.sum(&:length), mensagens: itens.size, rodadas: linhas.size,
               leitor: linhas.count { |linha| linha[:leitor] }, leitor_direto: linhas.count { |linha| linha[:leitor_direto] },
               palavra: linhas.count { |linha| linha[:palavra] }, palavra_direto: linhas.count { |linha| linha[:palavra_direto] },
               passou_do_prazo: linhas.count { |linha| linha[:caiu] == 'prazo' },
               outras_quedas: linhas.count { |linha| linha[:caiu] && linha[:caiu] != 'prazo' },
               p50_s: AvaliacaoDoLeitor.percentil(tempos, 0.5), p90_s: AvaliacaoDoLeitor.percentil(tempos, 0.9),
               effort: described_class::EFFORT, custo_usd: custo_ate_agora.round(4) }
    saida = ENV.fetch('HISTORICO_EVAL_SAIDA', nil)
    File.write(saida, JSON.pretty_generate(resumo: resumo, linhas: linhas)) if saida.present?
    puts JSON.pretty_generate(resumo)

    # Só medida: a avaliação falha apenas se não mediu tudo dentro do teto. A régua (leitor ≥ 11 de 12 por pergunta,
    # na maioria das rodadas) é lida no resumo.
    expect(linhas.size).to eq(AvaliacaoDoLeitor::ALVOS.size * AvaliacaoDoLeitor::REPETICOES), "parou no teto com #{linhas.size} rodadas"
  end
end
