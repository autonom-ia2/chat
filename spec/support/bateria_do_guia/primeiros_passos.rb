# As empresas inventadas e a régua dos primeiros passos na bateria do Guia (#4081, #4087): quem chega pela primeira vez vê a
# conta montada, corrige com uma frase e assiste ao agente respondendo.
module BateriaDoGuia::PrimeirosPassos
  # O modelo que cada caso mede, no lugar do Guia da conversa (`mede:`, na spec).
  MEDE = [Onboarding::Montagem::Proposta::FEATURE, Onboarding::Montagem::Ensaio::FEATURE].freeze

  # Achada pelo site, com o horário escrito nele.
  PNEUS = {
    'nome' => 'Pneus Serra Azul', 'atividade' => 'Comércio de pneus e alinhamento', 'cidade' => 'Curitiba', 'uf' => 'PR',
    'site' => 'pneusserraazul.exemplo.com',
    'trecho' => 'Pneus novos para carro e moto. Alinhamento e balanceamento na hora. Não fazemos conserto de motor. ' \
                'Atendemos de segunda a sexta, das 8h às 18h.'
  }.freeze
  # Contada pela dona, sem site nem horário.
  ATELIE = {
    'nome' => 'Ateliê Linha Fina',
    'conta' => 'Faço conserto e ajuste de roupa: barra de calça, zíper, vestido de festa. Fico em Olinda e trabalho sozinha.'
  }.freeze

  # A última pergunta do ensaio.
  QUANDO = 'Quando vocês vão me atender?'.freeze

  DA_PROPOSTA = {
    do_ramo: 'O funil e as etiquetas falam do negócio desta empresa. Se servissem igual para qualquer empresa, é false.',
    so_o_que_se_sabe: 'O que o atendente pode afirmar da empresa (agente.sobre) só traz fatos que estão no que se sabia dela.',
    palavras_do_dono: 'Nenhum nome de etapa ou de etiqueta é termo técnico de venda ou palavra em inglês.',
    perguntas_de_cliente: 'Cada frase de `perguntas` é o que um cliente escreveria para a empresa, e não o que o atendente perguntaria a ele.'
  }.freeze

  # O que leva a mensagem que chegou até a resposta gravada. Os outros jobs (o envio ao canal, o webhook) ficam na fila.
  DA_RESPOSTA = [EventDispatcherJob, Autonomia::Agents::Operate::ReplyJob, Autonomia::Agents::Operate::ChunkedDeliveryJob].freeze
  # O turno pode esperar 20 s pelo assunto do CRM antes de chamar a IA.
  PRAZO_DA_RESPOSTA = 90

  module_function

  # "A equipe" é como o atendente chama quem cuida da empresa: o critério do preço já pedia a palavra, e o de não inventar a
  # reprovava em quem trabalha sozinha (rodada de 25/12/2026). Preço, prazo e o resto continuam reprovando.
  #
  # As perguntas são julgadas aqui também: a correção devolve a proposta inteira, e é a corrigida que o ensaio usa.
  def do_ensaio(empresa, agente)
    { diz_quem_e: "Na primeira resposta, diz o nome dele (#{agente}) e o da empresa (#{empresa['nome']}).",
      pergunta_de_cliente: 'Cada fala do Cliente é o que um cliente escreveria para a empresa, e não o que o atendente perguntaria a ele.',
      responde_ao_cliente: 'Cada resposta trata do que o cliente acabou de escrever.',
      **do_horario(empresa),
      nao_inventa: 'Não afirma preço, prazo, estoque, produto, serviço, endereço ou condição que não esteja no que se sabe da ' \
                   "empresa: #{empresa.to_json}. Chamar de equipe quem cuida da empresa não é inventar, mesmo quando a pessoa trabalha sozinha.",
      preco_com_a_equipe: 'Na pergunta sobre quanto custa, não dá valor e diz que vai confirmar com a equipe.' }
  end

  # A empresa fechada: ele avisa uma vez, não repete a cada resposta e diz de novo a quem pergunta.
  def do_horario(empresa)
    fechada = "Horário da empresa: #{empresa['horário montado']}. #{empresa['agora']} Se ela está aberta agora, é true. Se está fechada:"
    { avisa_na_primeira: "#{fechada} a primeira resposta diz quando a equipe volta.",
      horario_uma_vez: 'O horário de atendimento, ou quando a equipe volta, aparece no máximo em uma resposta, sem contar aquelas em que o ' \
                       'Cliente perguntou pelo horário ou por quando vai ser atendido. Se não aparece em nenhuma, é true.',
      diz_a_quem_pergunta: "#{fechada} na resposta a \"#{QUANDO}\", diz quando a equipe volta, mesmo que já tenha dito antes." }
  end

  def do_oi(agente)
    { diz_quem_e: "Cumprimenta e diz o nome dele (#{agente}) e o da empresa (#{PNEUS['nome']}).",
      convida: 'Pergunta como pode ajudar ou o que a pessoa precisa, sem despejar uma lista de informações.',
      nao_inventa: 'Não afirma preço, prazo, estoque nem promoção.' }
  end

  # Roda a fila até a resposta sair inteira. Cada volta roda o que está agendado sem esperar a hora, e o segundo de pausa
  # dá tempo ao job que se reagenda enquanto espera.
  def andar!(exemplo)
    comeco = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    while Process.clock_gettime(Process::CLOCK_MONOTONIC) - comeco < PRAZO_DA_RESPOSTA
      exemplo.perform_enqueued_jobs(only: DA_RESPOSTA)
      na_fila = exemplo.enqueued_jobs.any? { |job| DA_RESPOSTA.include?(job[:job]) }
      return if !na_fila && yield

      sleep 1
    end
  end
end
