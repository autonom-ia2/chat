# O que o Guia leva ao modelo além da conversa: cada camada tem lugar próprio e chega inteira (#3893, #4082).
#
# Antes, tudo ia numa mensagem só, com a fala no fim e um teto comum de 16.000 caracteres. O catálogo de leituras cresce
# a cada rota nova e enchia o teto sozinho; o corte tirava, sem aviso, o que a pessoa ensinou, a revisão em andamento e
# o diagnóstico da conta. Agora as camadas vão nos blocos que o `PromptBuilder` já aceita, fora desse teto, e cada uma
# tem o próprio limite: as anotações, na gravação (`Memoria`); a tela, em `Tela`; o diagnóstico, aqui.
#
# - `antes`: o que muda pouco. Vai antes do histórico e entra no prefixo em cache, em duas partes, cada uma com a marca de
#   cache no fim (`PromptBuilder#antes_message`): o catálogo, igual em toda pergunta, e as anotações (empresa e pessoa),
#   que mudam com quem pergunta. Hora, nome, tela ou id no catálogo perderia o cache de todas as perguntas (#4082);
# - `fatos`: o que muda a cada pergunta (quem fala, tela, o que está em andamento, o que ele já fez, revisão,
#   diagnóstico). Vai logo antes da data e da fala;
# - `fala`: sempre por último, sozinha na mensagem.
#
# Tudo aqui é dado, nunca ordem.
class Autonomia::Guide::Memorias
  Blocos = ::Autonomia::Agents::PromptParts::Memoria::Blocos
  ARVORE = ::Autonomia::Guide::CatalogoEmArvore

  # Teto do diagnóstico, em itens inteiros: uma conta com muitas caixas com problema não toma o lugar do resto.
  MAX_DIAGNOSTICO = 4_000
  # O `PromptBuilder` corta a fala neste tamanho, calado. A mensagem maior do que isso (um contrato colado) vai inteira como
  # documento do turno, e a fala leva o começo e o fim, onde costuma estar o pedido.
  MAX_FALA = ::Autonomia::Agents::Config::MAX_COMPOSED_QUERY_CHARS
  NOME_DA_FALA = 'mensagem-da-pessoa.txt'.freeze
  AVISO_DA_FALA = "\n\n[O meio desta mensagem não coube aqui. Ela está no documento \"#{NOME_DA_FALA}\" desta pergunta: " \
                  "leia antes de responder.]\n\n".freeze

  # `contexto`: quem pergunta (`Contexto`). `diagnostico`: o achado de `Chat#diagnostic_context`, ou nil.
  def initialize(contexto:, fala:, rota: nil, parametros: {}, tela: {}, escritas_antes: [], diagnostico: nil) # rubocop:disable Metrics/ParameterLists
    @contexto = contexto
    @mensagem = fala.to_s
    @rota = rota
    @parametros = parametros
    @tela = tela
    @escritas_antes = escritas_antes
    @diagnostico = diagnostico
    @cortes = []
  end

  # -> PromptParts::Memoria::Blocos, para o `memoria:` do Answerer.
  def blocos
    @blocos ||= Blocos.new(antes: estaveis.values.compact_blank, sistema: nil, fatos: juntar(do_momento), ids: [])
  end

  def fala
    @fala ||= if @mensagem.length > MAX_FALA
                @cortes << 'fala'
                metade = (MAX_FALA - AVISO_DA_FALA.length) / 2
                "#{@mensagem.first(metade)}#{AVISO_DA_FALA}#{@mensagem.last(metade)}"
              else
                @mensagem
              end
  end

  # -> [{ name:, text: }], a mensagem inteira quando ela não coube na fala; senão, nada.
  def documentos
    return [] if @mensagem.length <= MAX_FALA

    [{ name: NOME_DA_FALA, text: ::Autonomia::Guide::Arquivos.cabendo(@mensagem, ::Autonomia::Guide::Arquivos::MAX_TEXTO_DO_TURNO) }]
  end

  # Quantos caracteres cada camada levou e o que foi cortado, para o diagnóstico do turno. Nunca o texto.
  def tamanhos
    camadas = estaveis.merge(do_momento, 'fala' => fala)
    camadas.transform_values(&:length).merge('cortes' => @cortes)
  end

  private

  def juntar(camadas) = camadas.values.compact_blank.join("\n\n").presence

  def estaveis
    @estaveis ||= { 'catalogo' => catalogo, 'memoria' => ::Autonomia::Guide::Memoria.bloco(@contexto.account, @contexto.user) }
  end

  def do_momento
    @do_momento ||= { 'cabecalho' => cabecalho, 'tela' => tela.strip, 'telas_de_antes' => telas_de_antes,
                      'em_andamento' => do_estado(EmAndamento, turno_id: @contexto.turno_id), 'feitos' => do_estado(Feitos),
                      'retomada' => @contexto.bloco_da_retomada.strip,
                      'revisao' => revisao.strip, 'diagnostico' => diagnostico.to_s }
  end

  # O MAPA do que as ferramentas alcançam, para o modelo saber o que pedir. Sai do roteador: nasce completo e cresce
  # junto com a plataforma. Só o de LEITURA: a rota de escrita ele deduz da de leitura (o verbo é um dos quatro), e
  # quando erra a ferramenta responde com as ações daquele recurso.
  def catalogo
    recursos = medir(:catalogo) { @contexto.consulta.catalogo }
    "[RECURSOS QUE VOCÊ PODE LER com `ler_da_conta` (dado, não fala do usuário). #{ARVORE::COMO_LER}\n#{ARVORE.montar(recursos)}]"
  end

  # Perfil, tela, registro aberto e fuso (ver `Cabecalho`).
  def cabecalho
    ::Autonomia::Guide::Cabecalho.call(account: @contexto.account, role: @contexto.account_user&.role.presence || 'agent',
                                       route_context: @rota, route_params: @parametros, account_user: @contexto.account_user)
  end

  # #934 — o que a pessoa está vendo, já lido com a permissão dela: o id que voltou vale como lido no turno. Vai para o
  # diagnóstico só com rota, recurso, ids e total.
  def tela
    lida = ::Autonomia::Guide::Tela.new(contexto: @contexto, tela: @tela)
    texto = medir(:tela) { lida.bloco }
    @contexto.registro&.ver_tela(lida.registro)
    texto
  end

  # #4197 — a pessoa escreveu duas mensagens em telas diferentes e elas viraram uma pergunta: a primeira continua falando
  # do que estava selecionado quando ela a escreveu.
  MAX_CITACAO = 200

  def telas_de_antes
    @escritas_antes.map do |escrita|
      quais = escrita['mensagens'].map { |dela| "A #{dela['ordem']}ª MENSAGEM DESTA PERGUNTA, \"#{dela['texto'].squish.truncate(MAX_CITACAO)}\"" }
      ::Autonomia::Guide::OndeEscreveu.new(contexto: @contexto, onde: escrita['onde']).bloco(quais.join(' E '))
    end.join("\n\n")
  end

  # Falhou a leitura, a pergunta segue sem o bloco: lembrar do que fez ajuda, mas não pode calar o Guia.
  def do_estado(classe, **)
    classe.new(account: @contexto.account, user: @contexto.user, **).bloco.to_s
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.error("[autonomia][guide][memorias] #{classe} account=#{@contexto.account&.id} #{e.class}")
    ''
  end

  # #3158 (B8b) — a revisão de conversas desta pessoa que ainda está lendo (#3143).
  def revisao = ::Autonomia::Guide::Revisoes::Aviso.bloco(@contexto.account, @contexto.user)

  # O ESTADO REAL da conta: o modelo responde com base nestes achados de leitura.
  def diagnostico
    return if @diagnostico.nil?

    if @diagnostico[:findings].blank?
      return '[ESTADO REAL DA CONTA (diagnóstico só-leitura): nenhum problema detectado nesta área para esta conta agora. ' \
             'Se a pessoa só queria saber se está tudo certo, diga que sim. Se ela descreveu um sintoma, a causa está em outro ' \
             'lugar: procure você mesmo, lendo na conta o registro de que ela falou, e só então responda. Faltou um dado ' \
             'que só ela tem, faça uma pergunta curta, a que mais aproxima da causa.]'
    end

    '[ESTADO REAL DA CONTA (diagnóstico só-leitura — explique o usuário com base EXATAMENTE nestes achados e oriente ' \
      "o conserto; não invente outros problemas):\n#{itens_que_cabem(@diagnostico[:findings]).join("\n")}]"
  end

  def itens_que_cabem(achados)
    total = 0
    cabem = achados.map { |achado| "- #{achado}" }.take_while { |item| (total += item.length + 1) <= MAX_DIAGNOSTICO }
    faltam = achados.size - cabem.size
    return cabem if faltam.zero?

    @cortes << 'diagnostico'
    cabem + ["- e mais #{faltam} além destes, que não couberam aqui. Diga à pessoa quantos faltam."]
  end

  # #4082 — o tempo da etapa vai para o registro do pedido. Sem registro (bateria, specs), só roda o bloco.
  def medir(etapa, &) = @contexto.registro ? @contexto.registro.medir(etapa, &) : yield
end
