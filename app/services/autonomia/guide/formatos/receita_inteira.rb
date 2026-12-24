# A receita da Automação livre numa consulta só (#4082). O Guia descia o esquema um pedaço por vez e gastava 8 das 10 idas
# estudando o formato: não sobrava ida para criar e ligar. Aqui vai junto o que quase toda automação usa: os gatilhos, as
# condições, os valores que ela lê, os passos comuns, as ações e as receitas prontas. O raro fica pelo nome, sob pedido.
#
# Nada é escrito à mão: tudo sai do esquema da receita e do catálogo do editor (`Automacao::Catalogo`).
class Autonomia::Guide::Formatos::ReceitaInteira
  ESQUEMA_DE = 'Autonomia::Automacao::Versao#receita'.freeze
  # Os passos que vão com o formato inteiro. Os outros vão com o nome e o que exigem.
  COMUNS = %w[esperar esperar_ate se parar acao mensagem avisar rodizio decidir extrair escrever card ia_assumir].freeze
  # Também fica sob pedido o que é raro e longo: partes, chaves do gatilho e as ações que mudam o cadastro da conta.
  PARTES_RARAS = %w[duas_versoes de_novo leituras].freeze
  CHAVES_RARAS = %w[selecao mudanca grupo_de_compra agenda_de_reserva pagina_id].freeze
  RECURSOS_RAROS = %w[labels custom_attribute_definitions companies inbox_members].freeze
  # As receitas prontas que servem de exemplo: uma com condição, mensagem e espera; outra com o rodízio.
  EXEMPLOS = %w[FORA_DO_HORARIO DIVIDIR_LEADS].freeze
  MAX_DESCRICAO = 100
  ALVOS = { 'Conversation' => 'conversa, mensagem ou ligação', 'Crm::Card' => 'card', 'Contact' => 'contato' }.freeze

  def initialize(esquema, catalogo)
    @esquema = esquema
    @catalogo = catalogo
    @definicoes = esquema['definitions']
    @forma = ::Autonomia::Guide::Formatos::FormaCurta.new(@definicoes)
  end

  def texto
    [
      'A receita inteira ({gatilho*, passos*: [passo]}; * = obrigatório; todo passo tem id e tipo). Monte com o que está ' \
      'aqui, sem outra consulta; só o que diz "peça" está em campo "receita.<nome>" ou "receita.passos.<tipo>".',
      *gatilho, *passos, *partes, *valores, *acoes, *exemplos
    ].join("\n")
  end

  private

  def gatilho
    regra = @esquema.dig('properties', 'gatilho')
    exige = exigencias(regra, 'tipo')
    tipos = juntos(regra.dig('properties', 'tipo', 'enum')) { |nome, tipo| exige[tipo] ? "#{nome} (#{exige[tipo].join('*, ')}*)" : nome }
    ["gatilho.tipo, com as chaves que ele exige: #{tipos}.", "gatilho, as outras chaves: #{@forma.objeto(regra, menos: ['tipo', *CHAVES_RARAS])}",
     "Pela frequencia: #{exigencias(regra, 'frequencia').map { |valor, chaves| "#{valor} exige #{chaves.join(', ')}" }.join('; ')}.",
     "Chaves raras do gatilho (peça \"receita.gatilho.<chave>\"): #{CHAVES_RARAS.join(', ')}."]
  end

  # Os nomes com ponto juntos pelo começo: `conversa.{id, status}`. O bloco escreve cada um, com o fim e o nome inteiro.
  def juntos(nomes)
    nomes.group_by { |nome| nome.split('.').first }
         .map { |base, grupo| "#{base}.{#{grupo.map { |nome| yield(nome.split('.', 2).last, nome) }.join(', ')}}" }.join('; ')
  end

  # O que cada valor da chave (o tipo do gatilho, a frequência) exige, das regras "se é este, então".
  def exigencias(regra, chave)
    regra['allOf'].each_with_object({}) do |caso, exige|
      condicao = caso.dig('if', 'properties', chave).to_h
      exigidas = caso.dig('then', 'required').to_a
      [*condicao['enum'], *condicao['const']].each { |valor| exige[valor] = exige[valor].to_a | exigidas } if exigidas.any?
    end
  end

  def passos
    comuns, raros = @definicoes.dig('passo', 'oneOf').partition { |passo| COMUNS.include?(tipo(passo)) }
    ['Passos:', *comuns.map { |passo| "- #{tipo(passo)} #{@forma.objeto(passo, menos: %w[id tipo])}#{descricao(passo)}" },
     "Outros passos (peça antes de usar): #{raros.map { |passo| tipo(passo) }.join(', ')}."]
  end

  def tipo(passo) = passo.dig('properties', 'tipo', 'const')

  def descricao(passo) = curta(passo['description'] || passo.dig('properties', 'tipo', 'description'))

  def curta(texto) = texto.present? ? " — #{texto.truncate(MAX_DESCRICAO, separator: ' ')}" : ''

  # As partes que os pedaços acima citam, e as que elas citam.
  def partes
    vistas = Set['passo']
    linhas = []
    while (nome = (@forma.citadas - vistas).first)
      vistas << nome
      linhas << parte(nome)
    end
    ['Partes:', *linhas]
  end

  def parte(nome)
    "- #{nome}: #{PARTES_RARAS.include?(nome) ? 'peça' : @forma.de(@definicoes[nome])}"
  end

  # Os caminhos de `{"$valor": "..."}`, por onde valem.
  def valores
    por_caminho = @catalogo['valores'].index_by { |valor| valor['caminho'] }
    linhas = @catalogo['valores'].group_by { |valor| onde(valor) }.map do |onde, lista|
      "- #{onde}: #{juntos(lista.pluck('caminho')) { |nome, caminho| campo(nome, por_caminho[caminho]) }}"
    end
    leem = ALVOS.map { |alvo, nome| "o de #{nome} lê #{@catalogo['alvos'][alvo].join(', ')}" }
    ["Valores ({\"$valor\": \"<caminho>\"}, como \"conversa.status\"). Gatilho: #{leem.join('; ')}.", *linhas]
  end

  def onde(valor)
    return "só no gatilho #{valor['so_no_gatilho']}" if valor['so_no_gatilho']
    return 'só nos gatilhos do mesmo assunto' if valor['so_nos_gatilhos']

    valor['so_na_espera'] ? 'só na condição do esperar_ate' : 'em qualquer gatilho que lê o começo'
  end

  def campo(nome, valor) = valor['atributos'] ? "#{nome}.<chave>" : com_opcoes(nome, valor)

  def com_opcoes(nome, item)
    opcoes = Array(item['opcoes']).pluck('valor')
    return nome if opcoes.empty?

    "#{nome} (#{opcoes.all?(String) ? opcoes.join('|') : 'bool'})"
  end

  # As ações do passo `acao`, com o que vai no caminho e no corpo. No gatilho de conversa, o card é só para ler (`Receita::Leitura`).
  def acoes
    acoes = @catalogo['passos'].select { |passo| passo['tipo'] == 'acao' }
    ['Ações do passo acao, com o corpo (caminho leva cada :parâmetro, como {"id": {"$valor": "card.id"}}; no gatilho de ' \
     'conversa, nada de card.* no caminho nem card.id no corpo):',
     *acoes.reject { |passo| rara?(passo) }.map { |passo| "- #{passo['acao']} #{corpo(passo)}" },
     "Também há ações de #{RECURSOS_RAROS.join(', ')} (peça formato_da_acao)."]
  end

  def rara?(passo) = RECURSOS_RAROS.include?(passo['acao'].split.last.split('/').first)

  def corpo(passo)
    abertos = passo['campos'].map { |campo| com_opcoes("#{campo['nome']}#{'*' if campo['obrigatorio']}", campo) }
    fixos = passo['fixos'].map { |nome, valor| "#{nome}: #{valor.to_json}" }
    campos = "{#{[*abertos, *fixos].join(', ')}}"
    passo['envelope'] ? "{#{passo['envelope']}: #{campos}}" : campos
  end

  def exemplos
    prontas = @catalogo['receitas'].select { |pronta| EXEMPLOS.include?(pronta['chave']) }
    ['Receitas prontas:', *prontas.map { |pronta| "- #{pronta['receita'].to_json}" }]
  end
end
