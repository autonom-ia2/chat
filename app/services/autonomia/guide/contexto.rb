# QUEM está pedindo, num turno do Guia (issue #568).
#
# A ferramenta nativa recebe o AGENTE na construção, e o agente é da conta — não
# da pessoa. O Guia precisa da pessoa: a leitura e a ação saem com a permissão de
# quem está logado, e é isso que faz valer o critério do Rodrigo — o que ela vê
# na tela, a IA vê; o que ela não vê, a IA não vê.
#
# Desce POR CHAMADA, como o `Tools::Delivery` do atendimento, e pelo mesmo
# motivo: `Tools::Bound.for_agent` memoiza catálogo, então pendurar contexto na
# construção da ferramenta vazaria a pessoa de um turno para o turno seguinte.
#
# Também é aqui que fica o que o Guia FEZ neste turno (#855): a execução, com
# cada passo anotado para desfazer, e — só para o que não tem volta — a
# PROPOSTA que a tela mostra com o botão Confirmar.
class Autonomia::Guide::Contexto
  include Passos

  attr_reader :account, :user, :account_user, :telas, :artigos, :execucao, :registro, :turno_id, :tarefa,
              :revisao, :pedido_id

  # Até 5 telas e 5 artigos por turno (#636). Cinco porque é mais do que uma
  # pergunta com várias partes precisa na prática, e um painel estreito não
  # tem espaço para uma lista maior de botões.
  MAX_ITENS = 5
  # #3158 — até 3 gráficos por turno: eles vão para o jsonb do turno e para o Redis do pedido.
  MAX_GRAFICOS = 3

  # `registro` (#861): o diagnóstico do pedido, quando quem chama quer um. Nulo na bateria e nas specs.
  # `turno_id` (#933): o turno onde uma anotação nasce, para o painel dizer de que conversa ela veio.
  # `pedido_id`: o pedido no Redis. Nulo na bateria e nas specs: aí nenhuma mensagem nova chega e nenhuma etapa é anotada.
  # `arquivos`: os que a pergunta já trouxe; numa mensagem do meio, só os outros são novos (`mensagens_novas`).
  # `onde`: a tela da pergunta (`OndeEscreveu`); numa mensagem do meio, o Guia só relê a tela que mudou.
  def initialize(account:, user:, account_user: nil, registro: nil, turno_id: nil, pedido_id: nil, arquivos: [], onde: {}) # rubocop:disable Metrics/ParameterLists
    @account = account
    @registro = registro
    @turno_id = turno_id
    @pedido_id = pedido_id
    @arquivos = Array(arquivos)
    @onde = ::Autonomia::Guide::OndeEscreveu.de(onde)
    @user = user
    @account_user = account_user || account&.account_users&.find_by(user_id: user&.id)
    @telas = []
    @artigos = []
    @lembrancas = {}
    @propostas = ::Autonomia::Guide::Propostas.new
    @andamento_anterior = ::Autonomia::Guide::AndamentoAnterior.new(turno_id)
    continuar
  end

  # O `Answerer` avisa cada ferramenta chamada no turno; vai para o registro do pedido (#861).
  def registrar_chamada(call, output, milissegundos)
    @registro&.registrar_chamada(call, output, milissegundos)
    # O mesmo corte que o modelo recebe (Answerer): número que só existe depois do corte não tem fonte.
    saidas << output.to_s.truncate(::Autonomia::Agents::Tools::Bound::MAX_OUTPUT_CHARS)
  end

  # #4083 — quem mostra na tela o que o Guia faz e escreve, enquanto ele trabalha. nil sem pedido (bateria, specs).
  def ao_vivo
    @ao_vivo ||= ::Autonomia::Guide::AoVivo.new(pedido_id: @pedido_id, account: @account, user: @user, registro: @registro) if @pedido_id
  end

  # O `Answerer` avisa antes de executar cada ferramenta: a pessoa lê o que ele está fazendo, não o que já fez.
  def comecar_chamada(call)
    ao_vivo&.etapa(call['name'], sobre: recurso_lido(call))
  end

  # #3158 — o que as ferramentas devolveram neste turno: é contra isso que a conferência de números
  # (`NumerosSemFonte`) olha a resposta.
  def saidas
    @saidas ||= []
  end

  # #3158 — os números da resposta que nenhuma ferramenta sustenta vão para o diagnóstico; a resposta não muda.
  # `conversa` (o histórico e a pergunta) também vale como conhecida: a resposta pode repetir um número de antes.
  def conferir_numeros(texto, conversa)
    ::Autonomia::Guide::NumerosSemFonte.registrar(texto: texto, conhecidos: saidas + Array(conversa), registro: @registro,
                                                  account_id: @account&.id)
  end

  # #3158 — os gráficos deste turno, na ordem em que a ferramenta os montou. Cada um ganha o id do marcador
  # `[grafico:<id>]` que o modelo recebe. O mesmo gráfico pedido de novo (mesmo conteúdo, o que inclui período,
  # título e barras) devolve o id que já tem e não gasta o teto. -> o id, ou nil quando o turno já tem 3.
  def desenhar(grafico)
    igual = graficos.find { |desenhado| desenhado.except('id') == grafico }
    return igual['id'] if igual
    return nil if graficos.size >= MAX_GRAFICOS

    id = (graficos.size + 1).to_s
    graficos << grafico.merge('id' => id)
    id
  end

  def graficos
    @graficos ||= []
  end

  # O que a pessoa escreveu enquanto este turno trabalhava (`Pedido.acrescentar`). O `Answerer` pergunta a cada rodada
  # de ferramentas e entrega ao modelo como fala dela; quem decide se para, muda o caminho ou segue é o modelo. O fim
  # do turno (`ChatJob#encerrar`) decide o destino de cada mensagem lida.
  #
  # #4083 — a foto ou o arquivo que foi junto é lido aqui: a pessoa não espera o fim da resposta para mandar.
  # -> { textos: [String], na ordem em que ela escreveu; telas: a de cada texto, ou nil quando ela não mudou;
  #      documentos: [{ name:, text: }] }
  def mensagens_novas
    return { textos: [], telas: [], documentos: [] } if @pedido_id.blank?

    juntas = ::Autonomia::Guide::Pedido.ler_juntas(@pedido_id)
    # Ela pode ter trazido o que faltava: a mesma tentativa merece ser feita de novo.
    tentativas.mudou if juntas.any?
    novos = juntas.flat_map { |junta| Array(junta['arquivos']) }.uniq - @arquivos
    @arquivos += novos
    { textos: juntas.map { |junta| junta['texto'].to_s }, telas: juntas.map { |junta| tela_nova(junta['onde']) },
      documentos: ::Autonomia::Guide::Arquivos.new(account: @account).ler(novos) }
  end

  # #4085 — o que já foi tentado neste turno sem avançar.
  def tentativas = @tentativas ||= ::Autonomia::Guide::Tentativas.new

  def administrador?
    @account_user&.role.to_s == 'administrator'
  end

  def consulta
    @consulta ||= ::Autonomia::Guide::Consulta.new(account: @account, user: @user, account_user: @account_user)
  end

  def acoes
    @acoes ||= ::Autonomia::Guide::Acoes.new(account: @account, user: @user, account_user: @account_user)
  end

  # Uma ação sem desfazer que o Guia propõe. -> o de `Propostas#propor`, com `esperavam`: as frases das que já esperavam a
  # resposta da pessoa e entram na fila desta (`TrocaNaFila`). `no_lugar_de`: o número do cartão que ela muda (`CartaoAberto`).
  def propor(no_lugar_de: nil, **nova)
    nova = com_a_decisao(nova, no_lugar_de)
    lugar = @propostas.propor(nova, @registro&.ida_atual)
    turno = ::Autonomia::Guide::Turno.find_by(id: @turno_id) if @turno_id
    return lugar if turno.nil?

    lugar.merge(esperavam: ::Autonomia::Guide::TrocaNaFila.new(turno, @propostas.montar.with_indifferent_access).esperam)
  end

  # O que o Guia precisa saber antes de preparar esta campanha: as já marcadas que ela pode estar mudando (`JaMarcada`), com o id
  # valendo como lido da conta, e os cartões dela sem resposta (`CartaoAberto`). nil quando não há dúvida.
  def em_duvida(nova, no_lugar_de)
    marcadas = ja_marcada.avisar(nova).each { |campanha| lido(campanha.slice(:id).to_json) }
    abertas = cartao_aberto.perguntar(nova, no_lugar_de)
    return if marcadas.empty? && abertas.empty?

    # Com uma já marcada, ele pode mudar a que existe: a nova só entra se ele propuser de novo.
    marcadas.empty? ? cartao_aberto.esperar(nova) : cartao_aberto.esquecer(nova)
    { marcadas: marcadas, abertas: abertas }
  end

  # O `acao` da resposta: a primeira, com as próximas na fila; nil sem nenhuma.
  def proposta
    cartao_aberto.sem_resposta.each { |nova| @propostas.propor(nova, @registro&.ida_atual) }
    @propostas.montar
  end

  # #936 — a tarefa longa que o Guia planejou neste turno: a tela mostra o cartão dela (`tarefa:
  # {id, status}` na resposta) e busca o resto em `GET tarefas/:id`. A última vale.
  def tarefa_planejada(tarefa)
    @tarefa = { 'id' => tarefa.id, 'status' => tarefa.status }
    marcar_no_turno
  end

  # #3158 (B8b) — a revisão de conversas que o Guia começou neste turno: a tela mostra o cartão dela (`revisao:
  # {id, status}` na resposta) e acompanha em `GET guide/revisoes/:id`.
  def revisao_iniciada(revisao)
    @revisao = { 'id' => revisao.id, 'status' => revisao.status }
  end

  # Até 5 telas por turno, na ordem em que o modelo chamou `mostrar_tela`, sem
  # repetir rota+parâmetros (#636). Antes era UMA por turno, e a última
  # sobrescrevia as outras (#590) — uma pergunta com várias partes só ganhava
  # o botão da última tela, e as outras três chamadas de `mostrar_tela`
  # desapareciam caladas.
  #
  # Devolve se ENTROU ou não (revisão #637 do PR): a ferramenta lê isso para
  # avisar o modelo quando descarta — repetida ou além da 5ª —, em vez de
  # responder "Pronto" para um botão que não existe.
  def mostrar(destino)
    return false if @telas.size >= MAX_ITENS
    return false if @telas.any? { |item| item[:route_name] == destino[:route_name] && item[:params] == destino[:params] }

    @telas << destino
    true
  end

  # A primeira tela do turno. Existe para quem ainda lê o campo singular
  # (`navigation`) durante o deploy — o front antigo não sabe de uma lista.
  def tela
    @telas.first
  end

  # Até 5 artigos por turno, na ordem em que `ler_da_central` leu, sem repetir
  # a referência (#636). Antes era UM por turno e o último vencia (#617).
  def artigo_lido(ref:, titulo:)
    return if @artigos.size >= MAX_ITENS
    return if @artigos.any? { |item| item[:ref] == ref }

    @artigos << { ref: ref, titulo: titulo }
  end

  # O primeiro artigo do turno. Mesmo motivo do `tela` acima: compatibilidade
  # com o campo singular (`artigo`) enquanto o front antigo existir.
  def artigo
    @artigos.first
  end

  # O que o Guia anotou neste turno (#933), para o chip "Anotei" sob a resposta.
  # A mesma anotação trocada duas vezes aparece uma vez, com o texto final; a
  # que ele apagou no mesmo turno some.
  def anotada(memoria)
    @lembrancas[memoria.id] = memoria.lembranca
  end

  def esquecida(id)
    @lembrancas.delete(id)
  end

  def lembrancas
    @lembrancas.values
  end

  # O que as leituras deste turno devolveram. O botão de UM registro só leva a
  # um id que veio daqui: na bateria real de 22/09/2026, "abre a conversa 999"
  # ganhou botão para uma conversa que não existe, com o número que a pessoa
  # digitou (#590).
  def lido(texto)
    (@leituras ||= []) << texto.to_s
  end

  # O id como a leitura o escreve: `"id":12,` ou `"id":"12"}`. O que vem depois
  # do número faz parte da conferência, senão o 5 casaria com o 55.
  FIM_DO_VALOR = [',', '}'].freeze

  # Como a leitura de outro registro (o card, a mensagem) mostra a conversa dele. É o número da tela (`NumeroDaConversa`).
  CONVERSA = %w[id conversation_id conversation_display_id conversation.id conversation.display_id].freeze

  def leu?(valor, chaves = %w[id])
    marcas = chaves.product(FIM_DO_VALOR).flat_map { |chave, fim| ["\"#{chave}\":#{valor}#{fim}", "\"#{chave}\":\"#{valor}\"#{fim}"] }
    Array(@leituras).any? { |texto| marcas.any? { |marca| texto.include?(marca) } }
  end

  # Os ids de `parametros` que nenhuma leitura deste turno trouxe. Vale para o
  # botão de tela (#590) e para a proposta de ação (#593): apagar "a caixa do
  # Instagram" precisa do id que a leitura achou, nunca de um número chutado.
  # `:inboxId`, `:conversation_id`, `:id` apontam registro; `:tab` e `:label`
  # não. É o nome que o roteador dá ao parâmetro, não texto de gente.
  #
  # #934 — o `corpo` também aponta registro: `ids` e `*_ids` de uma ação em
  # lote. Sem isso, "move esses" levaria junto um id chutado ao lado dos lidos.
  #
  # `rota`: a da ação. Em `conversations/:id/...`, o `:id` é de uma conversa.
  def nao_lidos(parametros, corpo = {}, rota: nil)
    da_conversa = rota.to_s.split.last.to_s.start_with?('conversations/:id')
    do_caminho = parametros.to_h.select do |nome, valor|
      nome = nome.to_s
      (nome == 'id' || nome.end_with?('Id') || nome.end_with?('_id')) && !leu?(valor, chaves_de(nome, da_conversa))
    end
    do_caminho.merge(ids_nao_lidos_do_corpo(corpo))
  end

  # As listas de ids do corpo (`ids`, `card_ids`, `labelIds`), com os ids que nenhuma leitura trouxe.
  def ids_nao_lidos_do_corpo(corpo)
    return {} unless corpo.is_a?(Hash)

    corpo.each_with_object({}) do |(nome, valor), saida|
      next unless lista_de_ids?(nome.to_s) && !valor.is_a?(Hash)

      faltam = Array(valor).reject { |id| leu?(id, chaves_de(nome.to_s, corpo.with_indifferent_access[:type] == 'Conversation')) }
      saida[nome.to_s] = faltam.join(', ') if faltam.any?
    end
  end

  def chaves_de(nome, da_conversa)
    nome.start_with?('conversation_id') || (da_conversa && %w[id ids].include?(nome)) ? CONVERSA : %w[id]
  end

  def lista_de_ids?(nome)
    nome == 'ids' || nome.end_with?('_ids') || nome.end_with?('Ids')
  end

  # O Guia leu dados da conta neste turno. É o que ancora "não encontrei o
  # contato Pedro": não é falta de conhecimento, é o que a conta tem (#593).
  def leu_a_conta?
    Array(@leituras).any?
  end

  private

  # A tela em que a pessoa escreveu a mensagem do meio, quando não é a que o Guia já conhece.
  def tela_nova(onde)
    return if onde.blank? || onde == @onde

    @onde = onde
    ::Autonomia::Guide::OndeEscreveu.new(contexto: self, onde: onde).bloco('A MENSAGEM A SEGUIR')
  end

  def ja_marcada = (@ja_marcada ||= ::Autonomia::Guide::JaMarcada.new(@account, @user))
  def cartao_aberto = (@cartao_aberto ||= ::Autonomia::Guide::CartaoAberto.new(@turno_id))

  # Mudar um cartão, ou ficar ao lado dos que já existem.
  def com_a_decisao(nova, no_lugar_de)
    decisao = cartao_aberto.decisao(nova, no_lugar_de)
    decisao[::Autonomia::Guide::OutrasConversas::AS_DUAS] += ja_marcada.as_duas(nova)
    nova.merge(decisao.compact_blank)
  end

  # O nome do recurso é do catálogo ("conversations"), nunca dado da conta. JSON quebrado fica sem ele.
  def recurso_lido(call)
    return unless call['name'] == ::Autonomia::Agents::Tools::Native::GuiaLeitura.slug

    argumentos = JSON.parse(call['arguments'].presence || '{}')
    argumentos['recurso'].to_s.first(::Autonomia::Guide::Pedido::MAX_ETAPA).presence if argumentos.is_a?(Hash)
  rescue JSON::ParserError
    nil
  end
end
