# O Guia FAZENDO a mudança na conta (issue #855).
#
# Antes (#568) toda mudança era só proposta, uma por turno, com o Confirmar na
# tela. Pedido de verdade quase sempre tem várias etapas, e o Guia caía num
# passo a passo para a pessoa fazer na mão: em 02/10/2026, na conta 18, "deixa
# esses agentes só nesta caixa" exigia criar a função, aplicá-la e ajustar a
# caixa — e virou um tutorial de seis itens.
#
# Agora ele executa, passo a passo, e devolve o que a plataforma respondeu —
# inclusive o id do que criou, para o passo seguinte usar. O pedido da pessoa já é
# a autorização (Rodrigo, 25/12/2026, #4085), com ou sem volta: o que tem volta fica
# anotado para desfazer por 5 dias, e do que não tem o modelo é avisado.
class Autonomia::Agents::Tools::Native::GuiaExecucao < Autonomia::Agents::Tools::Native::Base
  # O que volta da plataforma para o modelo. Pequeno: ele precisa do id e dos
  # campos principais do que mudou, não do registro inteiro.
  TETO = 2_000

  class << self
    # #2918: ESCREVE (faz a mudança na conta). Nas rodadas das prontas, a que escreve roda uma vez por turno.
    def escreve? = true

    def slug
      'executar_acao'
    end

    # #861 — o que pode ir para o registro de diagnóstico, com valor.
    def args_registraveis
      %w[acao descricao]
    end

    def description
      'Faz agora o que a pessoa pediu na conta (criar, alterar, apagar, mandar mensagem, disparar campanha), com a permissão ' \
        'dela. O pedido dela já basta, inclusive para o que não tem volta. Quase tudo ela desfaz com um toque por 5 dias. ' \
        'Alcança tudo o que a tela faz, inclusive vigiar a conta e avisar a pessoa ("me avisa se…" é POST autonomia/vigias). ' \
        'Devolve o que a plataforma respondeu, com o id quando há, e avisa se um campo pode ter sido descartado.'
    end

    def params
      [
        { 'name' => 'acao', 'type' => 'string',
          'description' => 'A ação, em linguagem de rota: "POST crm/pipelines", "PATCH inboxes/:id", ' \
                           '"DELETE labels/:id".' },
        { 'name' => 'descricao', 'type' => 'string',
          'description' => 'O que este passo fez, numa frase curta no idioma da pessoa, com palavras do dia a dia: ela lê isso ' \
                           'ao lado do Desfazer. Apagar se diz apagar. Passos do mesmo tipo levam a mesma frase ' \
                           '("Tirei uma etiqueta antiga do menu."), e a tela junta e conta.' },
        { 'name' => 'caminho_json', 'type' => 'string', 'required' => false,
          'description' => 'Preenche os ":id" da rota, como objeto JSON: {"id":"12"}.' },
        { 'name' => 'corpo_json', 'type' => 'string', 'required' => false,
          'description' => 'Os campos a gravar, como objeto JSON, no formato que formato_da_acao devolve.' }
      ]
    end
  end

  def call
    return recusa_sem_contexto if @operador.nil?

    acao = @params['acao'].to_s
    dados = { caminho: objeto('caminho_json'), corpo: objeto('corpo_json'), descricao: @params['descricao'].to_s }
    # #4253 — o que a mão da pessoa termina (ler o QR Code do WhatsApp) vira o cartão na conversa.
    na_conversa = ::Autonomia::Guide::NaConversa.no_lugar_de(acao, dados[:caminho], @operador)
    return na_conversa if na_conversa

    nao_lidos = @operador.nao_lidos(dados[:caminho], dados[:corpo], rota: acao)
    return sem_leitura(nao_lidos) if nao_lidos.any?

    fazer(acao, ::Autonomia::Guide::CartaoDaCampanha::CaixaDoPedido.new(@operador.account, acao, @operador.account_user).completar(dados))
  rescue ::Autonomia::Guide::Acoes::CorpoForaDoFormato, ::Autonomia::Guide::AndamentoAnterior::NaoRepetir => e
    e.message
  rescue ::Autonomia::Guide::Acoes::Recusada => e
    "#{e.message}#{vizinhas}"
  end

  private

  def fazer(acao, dados)
    falta = @operador.acoes.o_que_falta(acao, dados)
    # Sem ninguém para receber hoje, vale o que a pessoa pediu.
    return falta_algo(falta) if falta && falta[:mesmo_assim].nil?

    feito(acao, @operador.executar(acao, dados))
  end

  # A campanha sem número, público ou mensagem: só a pessoa sabe o que falta.
  def falta_algo(falta)
    opcoes = " As opções: #{falta[:opcoes].pluck(:rotulo).join('; ')}." if falta[:opcoes]
    "Não executei: #{falta[:falta]}#{opcoes} Se a pessoa ainda não disse, pergunte em uma frase curta; depois faça."
  end

  # O retorno da plataforma conta como leitura: o id do que acabou de ser
  # criado pode ser usado no passo seguinte sem ler a conta de novo. A recusa
  # leva o que o formato sabe do campo recusado, e o sucesso avisa do campo que
  # a plataforma pode ter descartado calada (#900).
  def feito(acao, resultado)
    return ["Não foi feito: #{resultado.mensagem}", resultado.dica].compact.join(' ') unless resultado.ok

    corpo = ::Autonomia::Guide::Resumo.new(corpo: resultado.corpo.to_s, teto: TETO).texto
    @operador.lido(corpo) if corpo.start_with?('[', '{')
    ["Feito. A plataforma respondeu: #{corpo}", (" Atenção: #{resultado.aviso}" if resultado.aviso),
     (' Isto não tem desfazer: não diga que dá para desfazer.' unless @operador.acoes.desfazivel?(acao))].join
  end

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

  def sem_leitura(nao_lidos)
    "Não executei: #{nao_lidos.map { |nome, valor| "#{nome} #{valor}" }.join(', ')} não veio de nenhuma " \
      'leitura da conta nem de um passo anterior nesta conversa. Leia a conta, ache o registro pelo nome que a ' \
      'pessoa disse e use o id que veio; se houver mais de um, pergunte qual; se não houver, diga que não existe.'
  end

  def recusa_sem_contexto
    'Não consigo mudar a conta agora porque não sei quem está pedindo. Explique como a pessoa faz na tela.'
  end
end
