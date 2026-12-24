# A receita da Automação livre numa consulta só (#4082). O Guia descia o esquema um pedaço por vez e gastava 8 das 10 idas
# estudando o formato: não sobrava ida para criar e ligar. Aqui vai junto o que quase toda automação usa: os gatilhos, as
# condições, os valores que ela lê, os passos comuns, as ações e as receitas prontas. O raro fica pelo nome, sob pedido.
#
# Nada é escrito à mão: tudo sai do esquema da receita e do catálogo do editor (`Automacao::Catalogo`).
class Autonomia::Guide::Formatos::ReceitaInteira
  ESQUEMA_DE = 'Autonomia::Automacao::Versao#receita'.freeze
  # Os passos que vão com o formato inteiro. Os outros vão com o nome e o que exigem.
  COMUNS = %w[esperar esperar_ate se parar acao mensagem avisar rodizio decidir extrair escrever card].freeze
  # Também fica sob pedido o que é raro e longo: partes, chaves do gatilho e as ações que mudam o cadastro da conta.
  PARTES_RARAS = %w[duas_versoes de_novo].freeze
  CHAVES_RARAS = %w[selecao mudanca grupo_de_compra agenda_de_reserva pagina_id].freeze
  RECURSOS_RAROS = %w[labels custom_attribute_definitions companies inbox_members].freeze
  ACOES_RARAS = ['POST contacts', 'POST contacts/:contact_id/customer', 'POST crm/cards/:card_id/contact'].freeze
  # A receita pronta que serve de exemplo: tem filtro, mensagem e espera.
  EXEMPLO = 'FORA_DO_HORARIO'.freeze
  # O gatilho mais usado, e o que o nome não conta: ele pega também a mensagem da equipe e a nota.
  MENSAGEM = 'mensagem.criada'.freeze
  MAX_DESCRICAO = 100
  # O único passo que os campos não explicam.
  COM_DESCRICAO = %w[rodizio].freeze
  PASSOS_DE_IA = ::Autonomia::Automacao::Receita::PassosDeIa
  ALVOS = { 'Conversation' => 'conversa, mensagem ou ligação', 'Crm::Card' => 'card', 'Contact' => 'contato' }.freeze
  REGISTROS = %w[conversa contato card reuniao].freeze

  def initialize(esquema, catalogo)
    @esquema = esquema
    @catalogo = catalogo
    @definicoes = esquema['definitions']
    @forma = ::Autonomia::Guide::Formatos::FormaCurta.new(@definicoes)
  end

  def texto
    [
      'A receita inteira: {gatilho*, passos*: [passo]}. * = obrigatório; todo passo tem id e tipo. Monte com o que está ' \
      'aqui, sem ler autonomia/automacoes/passos; só o que diz "peça" vem com campo "receita.<nome>" ou "receita.passos.<tipo>".',
      *gatilho, *passos, *partes, *valores, *acoes, exemplo
    ].join("\n")
  end

  private

  def gatilho
    regra = @esquema.dig('properties', 'gatilho')
    exige = exigencias(regra, 'tipo')
    tipos = juntos(regra.dig('properties', 'tipo', 'enum')) { |nome, tipo| exige[tipo] ? "#{nome} (#{exige[tipo].join('*, ')}*)" : nome }
    ["gatilho.tipo, com as chaves que ele exige: #{tipos}.", "gatilho, as outras chaves: #{@forma.objeto(regra, menos: ['tipo', *CHAVES_RARAS])}",
     "Pela frequencia: #{exigencias(regra, 'frequencia').map { |valor, chaves| "#{valor} exige #{chaves.join(', ')}" }.join('; ')}.",
     "dia_da_semana: #{regra.dig('properties', 'dia_da_semana', 'description')}", "#{MENSAGEM}: #{o_que_pega(regra, MENSAGEM)}.",
     "Chaves raras do gatilho (peça \"receita.gatilho.<chave>\"): #{CHAVES_RARAS.join(', ')}."]
  end

  # O que o gatilho pega, da descrição dos tipos ("mensagem.criada: chegou ou saiu uma mensagem…"): a primeira frase dele.
  def o_que_pega(regra, tipo) = regra.dig('properties', 'tipo', 'description').split("#{tipo}: ").last.split(';').first.split(' (').first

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

  def descricao(passo)
    return unless COM_DESCRICAO.include?(tipo(passo))

    texto = passo['description'] || passo.dig('properties', 'tipo', 'description')
    " — #{texto.truncate(MAX_DESCRICAO, separator: ' ')}"
  end

  # As partes que os pedaços acima citam, e as que elas citam.
  def partes
    vistas = Set['passo']
    linhas = []
    while (nome = (@forma.citadas - vistas).first)
      vistas << nome
      linhas << parte(nome)
    end
    ['Partes:', *linhas, onde_extrair_grava]
  end

  # O esquema diz só que o destino do extrair é um texto. Quem sabe os que valem é a conferência da receita.
  def onde_extrair_grava
    atributos = [*PASSOS_DE_IA::DESTINOS_DE_ATRIBUTO.map { |base| "#{base}." }, ::Autonomia::Automacao::CardDaConversa::DESTINO_DO_EXTRAIR]
    "destino do extrair: #{[*PASSOS_DE_IA::DESTINOS_FIXOS, *atributos.map { |base| "#{base}<chave>" }].join('|')} (chave que a conta já " \
      'tem). Telefone e e-mail não valem.'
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
    leem = ALVOS.map { |alvo, nome| "o de #{nome} lê #{(@catalogo['alvos'][alvo] & REGISTROS).join(', ')}" }
    # Só existem na execução: o catálogo não os traz.
    de_passo = '- de um passo anterior: ia.<id> (o texto que o escrever guardou); criado.<id> (o id do card ou contato que ele criou)'
    ["Valores ({\"$valor\": \"<caminho>\"}, como \"conversa.status\"). Gatilho: #{leem.join('; ')}.", *linhas, de_passo]
  end

  def onde(valor)
    return "só nos filtros do gatilho #{valor['so_no_gatilho']}, nunca nos passos" if valor['so_no_gatilho']
    return "só na condição do esperar_ate#{" do gatilho #{valor['so_nos_gatilhos'].join(', ')}" if valor['so_nos_gatilhos']}" if valor['so_na_espera']
    return 'em qualquer gatilho que lê o começo' unless valor['so_nos_gatilhos']

    "só nos gatilhos do mesmo assunto#{', e nos passos, não nos filtros' if valor['so_nos_passos']}"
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
     "Também há #{ACOES_RARAS.join(', ')} e ações de #{RECURSOS_RAROS.join(', ')} (peça formato_da_acao)."]
  end

  def rara?(passo) = ACOES_RARAS.include?(passo['acao']) || RECURSOS_RAROS.include?(passo['acao'].split.last.split('/').first)

  def corpo(passo)
    abertos = passo['campos'].map { |campo| com_opcoes("#{campo['nome']}#{'*' if campo['obrigatorio']}", campo) }
    fixos = passo['fixos'].map { |nome, valor| "#{nome}: #{valor.to_json}" }
    campos = "{#{[*abertos, *fixos].join(', ')}}"
    passo['envelope'] ? "{#{passo['envelope']}: #{campos}}" : campos
  end

  def exemplo
    "Exemplo: #{@catalogo['receitas'].find { |pronta| pronta['chave'] == EXEMPLO }['receita'].to_json}"
  end
end
