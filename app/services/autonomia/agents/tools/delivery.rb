# CONTEXTO DE ENTREGA de um turno de atendimento (#313).
#
# É o que permite uma ferramenta assíncrona existir sem que o `Bound` — ou o `Registry`, ou a própria
# ferramenta — passe a conhecer conversa e mensagem. O Responder cria este objeto, ele desce até o
# ponto de execução da ferramenta, e volta carregando as execuções que foram aceitas no turno e o
# resultado de cotação que o modelo leu nele.
#
# Desce POR CHAMADA (`Bound#execute(call, delivery:)`), não pela construção da ferramenta. É
# deliberado: `Tools::Bound.for_agent` tem DOIS chamadores — o `Answerer` e o `Specialist#tools`,
# que memoiza o catálogo na instância do model. Pendurar contexto na construção quebraria o caminho
# do especialista, que é justamente onde a cotação vai morar (o `Answerer` REMOVE do principal todo
# slug reservado por um especialista habilitado).
#
# SEM contexto (Testar, Copiloto, playground) a ferramenta continua no catálogo e devolve erro
# nomeado. Sumir do catálogo faria o Testar mentir sobre o agente de produção.
class Autonomia::Agents::Tools::Delivery
  attr_reader :conversation, :agent_inbox, :origin_message_id, :runs, :evento, :execucao_do_evento, :passagem, :ligacao, :ouvido

  # `origin_message_id` é a mensagem do cliente que abriu o turno. Ela entra na execução no momento
  # da criação (e não na promoção) porque é a chave que distingue um PEDIDO NOVO de um RETRY do
  # mesmo turno: o `ReplyJob` pode reexecutar o settle e refazer a chamada ao modelo, e sem essa
  # chave a segunda passada abriria uma cotação nova no portal.
  #
  # `evento` é o tipo do evento da cotação que acionou este turno (`Operate::ResponderAoEvento`, PR C), ou nil no
  # turno de uma mensagem do cliente. Com ele a ferramenta assíncrona recusa abrir execução nova
  # (`Bound#async_refusal`): um aviso do sistema não é pedido da pessoa.
  #
  # `execucao_do_evento` é a cotação daquele evento: com ela, a fala que ninguém conferiu com leitura no turno é
  # conferida contra o resultado DELA, e não contra o de outro bem da conversa (`Answerer#conferir_precos`).
  #
  # `passagem` é o id da passagem que abriu o turno da passagem (#1630, `Operate::ResponderAPassagem`), ou nil. Com ele
  # o principal não recebe as ferramentas que passam a conversa (`Answerer#enabled_agent_tools`).
  #
  # `marca_do_evento` é o `turno` do evento que não vem de uma execução (#3246b, o aviso de pagamento do Seguro Viagem,
  # `Tools::EventoDaViagem#marca`). Sem ela, o turno de evento é o de sempre (`evento:<execução>:<tipo>`).
  # rubocop:disable Metrics/ParameterLists
  def initialize(conversation:, agent_inbox:, origin_message_id: nil, evento: nil, execucao_do_evento: nil, passagem: nil,
                 marca_do_evento: nil)
    @conversation = conversation
    @agent_inbox = agent_inbox
    @origin_message_id = origin_message_id
    @evento = evento
    @execucao_do_evento = execucao_do_evento
    @passagem = passagem
    @marca_do_evento = marca_do_evento
    @runs = []
  end
  # rubocop:enable Metrics/ParameterLists

  def turno_da_passagem?
    @passagem.present?
  end

  def turno_de_evento?
    @evento.present?
  end

  # #3642 A1: as ferramentas de uma ligação de voz (Voz::Ferramentas). A consulta HTTP roda na hora, sem ir para segundo
  # plano (`ConsultaNoTurno.aplica?`): quem espera por ela, fala enquanto espera e entrega o resultado tardio é a Ponte.
  # `ligacao`: o registro da ligação (Call), onde a memória sob demanda deixa o rastro (#3824). nil fora dela.
  # `ouvido`: o que o cliente falou nela (Voz::OuvidoNaLigacao, #4147). nil fora dela.
  def na_ligacao!(ligacao = nil, ouvido: nil)
    @na_ligacao = true
    @ligacao = ligacao
    @ouvido = ouvido
  end

  def na_ligacao?
    @na_ligacao == true
  end

  # -> o que identifica ESTE TURNO nos dois caminhos (revisão da chat#718): a mensagem do cliente que o abriu, ou, no
  # turno de evento, que não tem mensagem de origem, a marca do evento (a execução e o tipo, a mesma de
  # `Tools::Evento#marca`). A nova tentativa do mesmo turno (o retry do `ReplyJob`, a segunda do `EventoJob`) dá o
  # mesmo valor; outro turno, ou outro evento, dá outro. Sem nenhum dos dois, um valor só deste objeto.
  def turno
    @turno ||= if @origin_message_id.present?
                 "mensagem:#{@origin_message_id}"
               elsif turno_de_evento?
                 @marca_do_evento.presence || "evento:#{@execucao_do_evento&.id}:#{@evento}"
               elsif turno_da_passagem?
                 "passagem:#{@passagem}"
               else
                 "entrega:#{SecureRandom.uuid}"
               end
  end

  # Quem dá a resposta da cobertura (EventoDaCobertura#entregue!): na ligação não há mensagem para conferir, e vale o que a agente falar
  # a partir de agora (#4147).
  def quem_respondeu
    na_ligacao? ? [Autonomia::Agents::Tools::EventoDaCobertura::NA_LIGACAO, ligacao&.id, Time.current.to_f.round(3)].join(':') : turno
  end

  # Quantas vezes ESTE turno já fez a mesma chamada COM SUCESSO (`pedido`: o resumo da ferramenta com os mesmos
  # argumentos), a partir de 0 (#1430, decisão A). "1 T42" e depois "mais um igual" são dois pedidos; o retry do turno
  # cria outro objeto e conta de novo do zero, então cada chamada reproduz o mesmo número. Só a resposta 2xx avança
  # (`concluir`): repetir depois de tempo esgotado, erro ou recusa é a MESMA tentativa, e leva a mesma chave — o tempo
  # esgotado pode ter gravado o pedido lá.
  def ocorrencia(pedido)
    ocorrencias[pedido]
  end

  def concluir(pedido)
    ocorrencias[pedido] += 1
  end

  # #1430 (desenho D): A JANELA DAS CONSULTAS HTTP EM SEGUNDO PLANO É DA RODADA. Cada pré-disparo
  # (`ConsultaNoTurno.nova_rodada`, uma vez por rodada de chamadas do modelo) abre uma janela nova; as consultas da
  # mesma rodada esperam juntas a mesma janela, sem somar. Sem pré-disparo (quem executa a chamada direto), a janela abre no primeiro disparo
  # e vale para as seguintes. `agora` e `espera` vêm de quem dispara (o relógio monotônico e
  # `ConsultaNoTurno::ESPERA_DO_TURNO`). -> [início, prazo].
  def abrir_janela_das_consultas(agora, espera)
    @reservas_da_rodada = Hash.new(0)
    @janela_das_consultas = [agora, agora + espera]
  end

  def janela_das_consultas(agora, espera)
    @janela_das_consultas ||= [agora, agora + espera]
  end

  # A ocorrência de uma chamada no PRÉ-DISPARO da rodada: duas chamadas idênticas na mesma rodada são dois pedidos, como
  # no síncrono, onde a primeira conclui antes de a segunda sair. Conta a partir da ocorrência atual do turno.
  def reservar_ocorrencia(pedido)
    @reservas_da_rodada ||= Hash.new(0)
    numero = ocorrencia(pedido) + @reservas_da_rodada[pedido]
    @reservas_da_rodada[pedido] += 1
    numero
  end

  # A resposta 2xx de UMA execução avança a ocorrência uma vez só, venha ela na janela ou já entregue por evento.
  def concluir_execucao(pedido, run_id)
    @execucoes_concluidas ||= Set.new
    concluir(pedido) if @execucoes_concluidas.add?(run_id)
  end

  # Os disparos deste turno que ainda não foram lidos, pela chamada do modelo (`call_id`) ou, sem ela, pela
  # Idempotency-Key. A execução da chamada TOMA o seu (`ConsultaNoTurno#resultado`): repetir a chamada depois não o reusa.
  def consultas
    @consultas ||= {}
  end

  def register(run)
    @runs << run if run.present?
    run
  end

  def any_runs?
    @runs.any?
  end

  # A COTAÇÃO JÁ EXISTE (#585): a ferramenta assíncrona foi recusada neste turno porque a conversa já
  # tem uma execução — pedido repetido, em andamento ou aberta neste turno. Quem conta ao principal é o
  # `Specialists::Runner`: sem isto, "nada abriu agora" viraria "não há cotação", e há.
  def marcar_cotacao_existente
    @cotacao_existente = true
  end

  def cotacao_existente?
    @cotacao_existente == true
  end

  # O QUE `ver_resultado_da_cotacao` DEVOLVEU AO MODELO NESTE TURNO (fatia 3 do #420), como
  # `ConferenciaDePrecos::Dados`. O `Answerer` confere a fala contra isto antes de ela sair. Duas chamadas
  # no mesmo turno somam.
  attr_reader :resultado_do_turno

  def registrar_resultado(dados)
    @resultado_do_turno = @resultado_do_turno ? @resultado_do_turno + dados : dados
  end

  # O MAPA E O CARTÃO DE CONTATO DO TURNO (#1479 F3): `enviar_localizacao` e `enviar_contato` marcam aqui, e o Responder
  # manda cada um numa mensagem própria depois do texto (`Operate::CartoesDoTurno`). Idempotente pelo tipo e pela chave:
  # o modelo que chama duas vezes no turno marca um cartão só. -> { 'tipo', 'chave', 'rich_message' }
  def marcar_cartao(cartao)
    @cartoes ||= {}
    @cartoes["#{cartao['tipo']}:#{cartao['chave']}"] ||= cartao
  end

  # UM CARTÃO DO TIPO POR TURNO (#3223): o novo substitui o do mesmo tipo marcado antes. O comparativo do Seguro Viagem:
  # duas cotações no mesmo turno mandam só o PDF da última.
  def trocar_cartao(cartao)
    @cartoes = @cartoes.to_h.reject { |_, marcado| marcado['tipo'] == cartao['tipo'] }
    marcar_cartao(cartao)
  end

  # Os cartões marcados no turno, na ordem em que foram marcados.
  def cartoes
    @cartoes.to_h.values
  end

  # O TURNO DA VOLTA COM A COBERTURA (#4066) consultou o seguro e recebeu as coberturas dele: a leitura terminou enquanto a IA
  # escrevia, e o agente não precisa da equipe para responder (`ResponderAoEventoDaCobertura`).
  def cobertura_em_maos!
    @cobertura_em_maos = true
  end

  def cobertura_em_maos? = @cobertura_em_maos == true

  # PARA ONDE A RESPOSTA SOBRE O SEGURO VAI (#4147, `Operate::DestinoDoSeguro`): a consulta guarda, a hora de postar confere. Vale o da
  # primeira consulta do turno. nil quando o turno não consultou os seguros.
  attr_reader :destino_do_seguro

  def seguro_para!
    return if @destino_do_seguro

    @destino_do_seguro = ::Autonomia::Agents::Operate::DestinoDoSeguro.marca(@conversation)
  end

  # AS MENSAGENS DO CLIENTE QUE ESTE TURNO LEU NO MEIO (#3225, `Operate::LeituraNoTurno`): só os ids, em memória, pelo
  # tempo do turno. É por aqui que a hora de postar e a ferramenta que confere o turno (`cotar_seguro_viagem`) sabem que a
  # mensagem mais nova do cliente já está com este turno (`ReplyJob.turno_superado?`). Vazio sem a leitura.
  def lidas_no_turno
    @lidas_no_turno.to_a
  end

  # As mensagens novas do cliente por causa das quais a emissão de uma garantia já parou neste turno (#3967): o modelo as leu
  # na volta, e a chamada seguinte não para por elas de novo.
  def ja_avisadas
    @ja_avisadas ||= []
  end

  # O leitor do turno (`Operate::LeituraNoTurno`), que o Responder deixa aqui para o `Answerer` passar ao laço. nil sem a
  # leitura (a flag desligada, o turno sem âncora, o Testar, o Copiloto).
  attr_accessor :leitura

  # #4011: a marcação num story deste turno (`Operate::MarcacaoNoStory`), que pede ao modelo um campo a mais na resposta e guarda o que
  # ele declarou. nil sem marcação ou sem a flag: o schema fica o de antes.
  attr_accessor :marcacao

  # #4148: a volta com a resposta do seguro (`Operate::DesfechoDaVolta`), que pede ao modelo um campo a mais: se a fala responde. nil fora dela.
  attr_accessor :volta

  # #4148: nela, o que ainda falta para falar do seguro (`Carteira::ComAEquipe::Motivo`), pela última consulta. nil: nada.
  attr_accessor :falta_no_seguro

  # #4010: os avisos que quem é da equipe recebeu (`AvisosDaEquipe`), que também pedem um campo na resposta. nil para os demais: o schema
  # fica o de antes.
  attr_accessor :avisos_da_equipe

  # Quem pede um campo a mais ao modelo neste turno. A segunda ida da volta (`InsistirNaVolta`) só pede o dela: o que os outros leram na
  # primeira continua valendo.
  def campos_do_turno = [marcacao, volta, avisos_da_equipe].compact

  # Os ids das mensagens que o agente recebe neste turno (`Responder#answer`, também na passagem e no evento): a memória
  # sob demanda (#3824) não os devolve de novo. Na ligação e no Testar, vazio.
  attr_writer :janela

  def janela = @janela || []

  def ler_no_turno(ids)
    @lidas_no_turno = (lidas_no_turno + Array(ids)).uniq
  end

  private

  def ocorrencias
    @ocorrencias ||= Hash.new(0)
  end
end
