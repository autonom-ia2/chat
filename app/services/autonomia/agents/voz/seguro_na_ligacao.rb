# O seguro do cliente na ligação (#4147; Part of #4066): a mesma consulta do texto (Tools::Native::SegurosDoCliente), com a mesma
# confirmação de quem é, e o que muda por ser voz. Fica aqui o que é só da ligação:
#
# - BLOCO: o que a agente sabe sem consultar. No GPT-Live a voz não vê as ferramentas, e sem isto ela diria que não sabe do seguro;
# - ORIENTACOES: as que no texto mandam escrever ou esperar outra mensagem;
# - `leu?`: a apólice que ainda não foi lida. Quem está na linha espera um pouco, e a agente responde ali mesmo. Não deu tempo: a
#   resposta sai sozinha, por escrito, quando a ligação acaba (Operate::CoberturaLidaJob).
module Autonomia::Agents::Voz::SeguroNaLigacao
  Consulta = Autonomia::Agents::Tools::Native::SegurosDoCliente

  BLOCO = <<~BLOCO.strip
    # O seguro do cliente
    - Você consegue ver os seguros deste cliente nesta ligação (seguros_do_cliente). Quando ele perguntar do seguro dele (até quando vale, o que cobre, a franquia, o preço, a parcela), consulte antes de responder e antes de pedir qualquer dado: quase sempre já sabemos quem é pelo número de onde ele liga.
    - Só peça CPF, data de nascimento ou placa quando a consulta disser que falta, um dado por vez. O que ele já mandou por escrito ou já disse vale: não peça de novo. Onde a consulta falar em escrever ou mandar, ele pode falar; se preferir, manda aqui no WhatsApp, sem desligar.
    - Fale só o que ele perguntou, em uma ou duas frases. Não leia a lista de coberturas nem o número da apólice em voz alta: se ele quiser guardar, mande por escrito.
    - Pediu a apólice ou o PDF: consulte já com `pdf`, sem perguntar se pode mandar, porque ele acabou de pedir. O arquivo sai aqui no WhatsApp, e a consulta diz se saiu; só diga que mandou quando ela disser.
    - Da parcela, fale quantas, quanto e quando, e diga que por aqui você não vê se ela já foi paga.
    - Bateu, foi roubado ou precisa de guincho: consulte na hora, antes de pedir qualquer coisa; se o telefone da assistência não vier, peça só a placa e consulte de novo. Fale o telefone devagar, em grupos, e mande também por escrito.
    - Ter a cobertura não é promessa de pagamento: quem decide cada caso é a seguradora.
  BLOCO

  ORIENTACOES = {
    precisa_confirmar: "#{Consulta::EMERGENCIA}ainda não sabemos quem liga deste número. Peça só o CPF, com naturalidade, e confira o que " \
                       'entendeu. Depois peça a data de nascimento ou a placa do carro, e consulte com os dois. O que ele já mandou por ' \
                       'escrito ou já disse vale: não peça de novo. Se ele preferir, manda a foto do documento aqui no WhatsApp, sem ' \
                       'desligar. Se o seguro é de uma empresa, não peça nada: chame a equipe.',
    cpf_nao_escrito: "#{Consulta::EMERGENCIA}não deu para confirmar o CPF pela voz. Peça para ele mandar o CPF escrito, ou a foto do " \
                     'documento, aqui no WhatsApp, sem desligar, e consulte de novo quando chegar. O outro dado que ele já disse, não ' \
                     'peça de novo.',
    lendo: 'Deu certo, e a apólice ainda está sendo lida. Diga numa frase que o que está "a caminho" aqui vai por escrito, no WhatsApp ' \
           'dele, logo depois da ligação, e siga ajudando no que ele precisar. Ela sai sozinha: não chame a equipe e não ponha isso no ' \
           'combinado. Se a conversa seguir e ele perguntar de novo, consulte de novo. Não diga que não achou. Se ele perguntou outra ' \
           'coisa que está aqui (até quando vale, preço, seguradora), responda. Se ele precisa de socorro agora, fale o telefone de ' \
           '`assistencia` ou, sem ele, o do site oficial da seguradora.'
  }.freeze

  # Quanto quem está na linha espera a leitura da apólice. Cabe no teto da Ponte (EsperaDaFerramenta::PRAZO), e enquanto isso a agente
  # segue falando.
  ESPERA = 25.seconds
  PASSO = 1.second
  # Na thread da ferramenta: a resposta já vai sozinha por escrito, e o fim da ligação não a guarda como resultado tardio, mesmo com a
  # ferramenta ainda rodando (EsperaDaFerramenta::NoFim).
  VAI_POR_ESCRITO = :autonomia_vai_por_escrito
  # No registro da ligação: a resposta da cobertura vai por escrito depois dela, e o resumo não a conta como coisa por fazer.
  A_CAMINHO = 'cobertura_a_caminho'.freeze
  # Para o resumo da ligação (Waha::Ligacoes::Resumo).
  JA_VAI = 'O sistema já vai mandar ao cliente por escrito, sozinho, o que ficou de responder sobre o seguro dele (a cobertura, a ' \
           'parcela ou o PDF da apólice). Isso não falta enviar nem ficou por fazer.'.freeze

  module_function

  # A agente consulta os seguros nesta conversa por voz: a opção ligada nela, e o canal em que se sabe o número de quem liga.
  def vai?(agent, conversation)
    Array(agent.ferramentas_nativas).include?(Consulta::SLUG) && aqui?(conversation)
  end

  # A ligação é só do WhatsApp. Nos canais em que a pessoa confirma quem é escrevendo, a consulta não teria de quem falar
  # (Carteira::NumeroDaConversa.da, com `ligacao`).
  def aqui?(conversation) = Carteira::NumeroDaConversa.whatsapp?(conversation) && Consulta.no_turno?(conversation)

  # Os dados antes da orientação: o resultado que chega depois do fim da ligação é guardado cortado (EsperaDaFerramenta::SAIDA_MAX), e o que
  # o cliente perguntou está neles.
  def resposta(situacao, dados)
    { situacao: situacao, **dados, orientacao: ORIENTACOES.fetch(situacao) { Consulta::ORIENTACOES.fetch(situacao) } }.to_json
  end

  # A consulta do bloco, e o que ela devolve. Com a apólice ainda sendo lida, a `volta` fica agendada. Na ligação, ele espera um pouco na
  # linha, e a consulta é refeita: quem desliga antes de ouvir recebe a resposta por escrito, e para quem ouviu ela cala.
  def consultar(delivery, volta:)
    seguros = yield
    dados = seguros.call
    return [seguros, dados] if seguros.lendo.empty?

    seguros.lendo.each { |assunto, apolice| volta.call(apolice, assunto) }
    return [seguros, dados] unless delivery.na_ligacao?

    Thread.current.thread_variable_set(VAI_POR_ESCRITO, true)
    return [seguros, dados] unless leu?(seguros.lendo)

    seguros = yield
    [seguros, seguros.call]
  end

  # A leitura terminou enquanto ele esperava na linha? lendo: { assunto => seguro } (Carteira::SegurosParaOAgente#lendo).
  def leu?(lendo)
    ate = Process.clock_gettime(Process::CLOCK_MONOTONIC) + ESPERA
    until lendo.all? { |assunto, apolice| Carteira::Coberturas.pronta?(apolice.reload, assunto) }
      return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= ate
      return false if lendo.values.any? { |apolice| Carteira::Coberturas.desistiu?(apolice) }

      sleep PASSO
    end
    true
  end
end
