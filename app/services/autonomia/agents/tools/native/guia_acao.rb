# A ideia do PRÓPRIO Guia, para a pessoa aceitar (#568, #4085).
#
# O que ela pediu, o Guia faz na hora (`executar_acao`), com ou sem volta. Aqui fica o que ele sugere por conta própria:
# a tela mostra a frase e os botões, e só o toque dela executa, por outra rota. Quem sabe se foi pedido ou ideia é o modelo,
# que leu a conversa.
class Autonomia::Agents::Tools::Native::GuiaAcao < Autonomia::Agents::Tools::Native::Base
  class << self
    # #2918: ESCREVE (propõe uma mudança na conta (o cartão com o Confirmar)). Nas rodadas das prontas, a que escreve roda uma vez por turno.
    def escreve? = true

    def slug
      'propor_acao'
    end

    # #861 — o que pode ir para o registro de diagnóstico, com valor.
    def args_registraveis
      %w[acao descricao]
    end

    def description
      'Oferece à pessoa uma ideia SUA, que ela não pediu (um próximo passo, o conserto de algo que você achou). Não executa: a ' \
        'tela mostra a ideia com os botões de aceitar e recusar abaixo da sua resposta. O que ela pediu não passa por aqui: ' \
        'faça com executar_acao.'
    end

    def params
      [
        { 'name' => 'acao', 'type' => 'string',
          'description' => 'A ação, em linguagem de rota: "POST conversations/:conversation_id/messages".' },
        { 'name' => 'descricao', 'type' => 'string',
          'description' => 'O que vai acontecer, numa frase curta no idioma da pessoa: ela lê isso antes de ' \
                           'confirmar. Apagar se diz apagar.' },
        { 'name' => 'caminho_json', 'type' => 'string', 'required' => false,
          'description' => 'Preenche os ":id" da rota, como objeto JSON: {"id":"12"}.' },
        { 'name' => 'corpo_json', 'type' => 'string', 'required' => false,
          'description' => 'Os campos a gravar, como objeto JSON, no formato que formato_da_acao devolve.' }
      ]
    end
  end

  def call
    return recusa_sem_contexto if @operador.nil?

    dados = { caminho: objeto('caminho_json'), corpo: objeto('corpo_json'),
              descricao: @params['descricao'].to_s }
    # #4253 — o que a mão da pessoa termina (ler o QR Code do WhatsApp) não pede "Sim": vira o cartão na conversa.
    na_conversa = ::Autonomia::Guide::NaConversa.no_lugar_de(@params['acao'], dados[:caminho], @operador)
    return na_conversa if na_conversa

    nao_lidos = @operador.nao_lidos(dados[:caminho], dados[:corpo], rota: @params['acao'])
    return sem_leitura(nao_lidos) if nao_lidos.any?

    preparar(dados)
  rescue ::Autonomia::Guide::Acoes::CorpoForaDoFormato => e
    # A ação existe; o que falta corrigir é o corpo. A recusa já traz o formato.
    e.message
  rescue ::Autonomia::Guide::Acoes::Recusada => e
    # A recusa da própria plataforma, em português, volta PARA O MODELO — que
    # pergunta o que falta em vez de prometer o que não vai acontecer.
    "#{e.message}#{vizinhas}"
  end

  private

  def preparar(dados)
    dados = ::Autonomia::Guide::CartaoDaCampanha::CaixaDoPedido
            .new(@operador.account, @params['acao'], @operador.account_user).completar(dados)
    descricao = @operador.acoes.descrever(@params['acao'].to_s, dados)
    preparada(descricao, @operador.propor(nome: @params['acao'].to_s, dados: dados, descricao: descricao))
  end

  # As ações que EXISTEM para o recurso que ele tentou. O catálogo de escrita
  # tem 16.245 caracteres e não cabe no prompt de toda pergunta; aqui ele chega
  # no único momento em que faz falta — quando o modelo errou o nome —, e só o
  # pedaço que interessa.
  def vizinhas
    return '' if ::Autonomia::Guide::Acoes.so_na_tela?(@params['acao'])

    existentes = ::Autonomia::Guide::Rotas.vizinhas(@operador.acoes.catalogo, @params['acao'])
    return '' if existentes.blank?

    " Para isto, o que existe é: #{existentes.join(', ')}."
  end

  def objeto(nome)
    texto = @params[nome].to_s.strip
    return {} if texto.blank?

    valores = JSON.parse(texto)
    valores.is_a?(Hash) ? valores.deep_symbolize_keys : {}
  rescue JSON::ParserError
    {}
  end

  # O que o modelo precisa saber depois de propor: a tela já mostra os valores, e repeti-los na resposta empurra o botão para
  # fora da vista de quem vai tocar.
  def preparada(descricao, quantas)
    falta = " Ainda falta algo nela (#{descricao[:conserto][:falta]}), e o botão da tela resolve." if descricao[:conserto]
    fila = " São #{quantas} ideias neste turno: a tela mostra uma de cada vez." if quantas > 1
    "A ideia está na tela, abaixo da sua resposta: \"#{descricao[:frase]}\".#{falta}#{fila} Ofereça em UMA frase curta, sem " \
      'repetir os valores. Nada foi feito ainda.'
  end

  # Alterar ou apagar aponta para UM registro, e o id dele sai de uma leitura da
  # conta — nunca de um número chutado ou digitado. É o que troca a antiga regra
  # "com o nome sozinho eu não aponto" (#593): o nome se resolve lendo.
  def sem_leitura(nao_lidos)
    "Não preparei a ação: #{nao_lidos.map { |nome, valor| "#{nome} #{valor}" }.join(', ')} não veio de nenhuma " \
      'leitura da conta nesta conversa. Leia a conta, ache o registro pelo nome que a pessoa disse e use o id ' \
      'que veio; se houver mais de um, pergunte qual; se não houver, diga que não existe.'
  end

  def recusa_sem_contexto
    'Não consigo preparar a ação agora porque não sei quem está pedindo. Explique como a pessoa faz na tela.'
  end
end
