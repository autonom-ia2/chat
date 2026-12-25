# O Guia LENDO a conta, por decisão de quem leu a pergunta (issue #568).
#
# Antes disto a leitura era uma ESTEIRA: um modelo escolhia uma rota no escuro,
# o código adivinhava o que encolher, e quem escrevia a resposta recebia um
# pacote pronto que nunca pediu. Não havia volta — nem para pedir a página
# seguinte, nem para pedir outro campo, nem para fazer a segunda leitura de uma
# pergunta que precisa de duas.
#
# Medido em produção em 21/09/2026: a esteira entregou 67 mil caracteres para
# "quantas conversas abertas eu tenho?" e o `gpt-5.6-sol` respondeu *"o que você
# precisa fazer na plataforma?"*. Com os mesmos dados em 3,6 mil, respondeu
# "você tem 47", nas duas execuções. O que quebrou não foi o dado: foi entregar
# tudo de uma vez a quem não pediu.
#
# Aqui quem pede é o modelo, e ele pode pedir de novo.
class Autonomia::Agents::Tools::Native::GuiaLeitura < Autonomia::Agents::Tools::Native::Base
  # Orçamento de UMA leitura. Fica abaixo do teto de saída de ferramenta
  # (`Tools::Bound::MAX_OUTPUT_CHARS`, 8.000) porque estourá-lo corta JSON no
  # meio. É pequeno de propósito: o modelo tem mais rodadas, e uma resposta que
  # ele consegue usar vale mais do que uma resposta grande que ele ignora.
  TETO = 6_000

  # #4082 (1.7) — ler até o fim um texto que não coube.
  TEXTO_COMPRIDO = [
    { 'name' => 'item', 'type' => 'string', 'required' => false,
      'description' => 'O id de UM item da lista, para ler até o fim um texto comprido, como um e-mail, junto com ' \
                       '`campos`.' },
    { 'name' => 'parte', 'type' => 'string', 'required' => false,
      'description' => 'Qual parte de um texto comprido ler, começando em 1.' }
  ].freeze

  class << self
    # #2918: LÊ (lê a conta). Nas rodadas das prontas, a que escreve roda uma vez por turno.
    def escreve? = false

    def slug
      'ler_da_conta'
    end

    # #861 — o que pode ir para o registro de diagnóstico, com valor.
    def args_registraveis
      %w[recurso parametros_json status pagina campos item parte]
    end

    def description
      'Lê dados reais da conta, com a permissão de quem está falando. Devolve os itens que couberam, os campos que cada um ' \
        'tem e uma nota: o total do recorte pedido, quando a plataforma informa, e se veio só uma parte. É daqui que sai o id ' \
        'de cada registro. Nome, idioma, fuso e outras configurações da própria conta são o recurso "conta".'
    end

    def params
      [
        { 'name' => 'recurso', 'type' => 'string',
          'description' => 'O recurso, com o nome que está na lista RECURSOS QUE VOCÊ PODE LER: "inboxes", ' \
                           '"crm/pipelines", "contacts/:id".' },
        # Objeto de chaves livres não existe em strict mode — a OpenAI recusa a
        # chamada inteira com 400 e o agente fica MUDO. Por isso o que varia vem
        # como texto JSON, e o que é fixo vem como campo próprio.
        { 'name' => 'parametros_json', 'type' => 'string', 'required' => false,
          'description' => 'Preenche os ":id" da rota, como objeto JSON. Para "contacts/:id", ' \
                           '{"id":"123"}. O que não for ":" da rota vai como filtro da leitura, do jeito que ' \
                           'a tela manda: para "crm/kanban", {"pipeline_id":"10"} traz o funil 10.' },
        { 'name' => 'status', 'type' => 'string', 'required' => false,
          'description' => 'Filtra a listagem por situação, quando o recurso aceitar (ex.: "open", "resolved").' },
        { 'name' => 'pagina', 'type' => 'string', 'required' => false,
          'description' => 'Número da página da lista.' },
        { 'name' => 'campos', 'type' => 'array', 'items' => 'string', 'required' => false,
          'description' => 'Quais campos de cada item você quer (ex.: "meta.sender.name"). Com poucos campos ' \
                           'cabem muito mais itens na resposta.' }
      ] + TEXTO_COMPRIDO
    end
  end

  def call
    return recusa_sem_contexto if @operador.nil?

    @operador.tentativas.tentar(self.class.slug, @params['recurso'].to_s, parametros.merge(filtros, trecho)) { ler }
  end

  private

  def ler
    lido = @operador.consulta.ler(@params['recurso'].to_s, parametros, filtros, campos: campos, teto: TETO, trecho: trecho)
    # O botão de UM registro confere o id contra o que foi lido (#590), e o
    # portão de confiança sabe que a resposta se apoia na conta (#593). Só conta
    # leitura que devolveu dados — lista vazia inclusive, que é o que sustenta
    # "não encontrei". Recusa e falha voltam em texto, não em JSON.
    return lido unless lido.start_with?('[', '{')

    @operador.tentativas.avancou
    @operador.lido(lido)
    lido
  end

  def trecho = { item: @params['item'], parte: @params['parte'] }

  # JSON malformado vindo do modelo não pode derrubar o turno: vira hash vazio,
  # e a `Consulta` recusa com "preciso saber qual id" — frase que o modelo lê e
  # trata pedindo o dado à pessoa.
  def parametros
    texto = @params['parametros_json'].to_s.strip
    return {} if texto.blank?

    valores = JSON.parse(texto)
    valores.is_a?(Hash) ? valores : {}
  rescue JSON::ParserError
    {}
  end

  def filtros
    { 'status' => @params['status'], 'page' => @params['pagina'] }.compact_blank
  end

  def campos
    Array(@params['campos']).map(&:to_s).reject(&:blank?).presence
  end

  # Sem saber QUEM está perguntando não dá para ler nada: a leitura sai com a
  # permissão da pessoa, e não existe permissão "do agente". Acontece no Testar
  # e no playground, onde não há ninguém logado. Recusa nomeada, que o modelo lê
  # e trata — nunca um turno morto.
  def recusa_sem_contexto
    'Não consigo ler a conta agora porque não sei quem está perguntando. Responda pelo que você já sabe.'
  end
end
