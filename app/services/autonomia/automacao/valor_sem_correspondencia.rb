# O filtro de texto cujo valor não é nenhum dos valores que a conta tem (#3474): "o último anúncio clicado contém auto"
# numa conta sem anúncio com esse pedaço, ou uma etiqueta que a conta não tem. A automação fica ligada e nunca casa, e a equipe só
# descobre pelo cliente (a mesma classe do #3471). Devolve os filtros assim, para o editor avisar o que escolher. Não recusa:
# o nome pode aparecer depois (o primeiro cliente de um anúncio novo, uma etiqueta que outra automação cria).
#
# Só nos operadores positivos (igual e contém): é neles que um valor sem correspondência faz o filtro nunca casar. Em
# "diferente" e "não contém" o filtro casa sempre, e mandar trocar o valor ("a conversa NÃO tem a etiqueta spam", sem a
# etiqueta ainda) seria um aviso falso.
#
# Só os valores que a conta lista de verdade: o último anúncio clicado (NomesDeAnuncio) e as etiquetas da conversa e do contato.
# O nome da campanha (`mensagem.campanha`) fica de fora: a campanha que a própria automação dispara só nasce no disparo.
# O anúncio só entra para quem pode vê-lo (Crm::AnuncioDeOrigem); sem a permissão, não há nome a sugerir.
module Autonomia::Automacao::ValorSemCorrespondencia
  OPERADORES = %w[igual contem].freeze
  # O operador que procura um pedaço, no texto (Condicao.contem?).
  PEDACO = %w[contem].freeze
  # O que a tela mostra como exemplo; o resto é `total`.
  EXEMPLOS = 6
  TIPOS = { 'card.anuncio' => 'anuncio', 'conversa.etiquetas' => 'etiqueta_da_conversa',
            'contato.etiquetas' => 'etiqueta_do_contato' }.freeze
  # A etiqueta é um item de lista: "contém" acha o item inteiro. O anúncio é texto: acha o pedaço.
  EM_LISTA = %w[etiqueta_da_conversa etiqueta_do_contato].freeze

  module_function

  # [{ 'tipo', 'valor', 'opcoes', 'total' }] dos filtros da versão ativa; vazio = nada a avisar.
  def avisos(automacao, account_user, user = account_user&.user)
    receita = automacao.versao_ativa&.receita
    return [] unless receita.is_a?(Hash)

    conhecidos = {}
    filtros(receita).filter_map { |condicao| aviso(condicao, automacao.account, [user, account_user], conhecidos) }.uniq
  end

  # Os filtros de texto do "Só se" do gatilho, do "se" e do "esperar até", com as condições de várias partes abertas.
  def filtros(receita)
    folhas_da(receita).select { |folha| TIPOS.key?(folha.dig('campo', '$valor')) }
  end

  # Todas as condições simples da receita: as do "Só se" do gatilho, do "se" e do "esperar até".
  def folhas_da(receita)
    passos = ::Autonomia::Automacao::Receita.new(receita, conta: nil, account_user: nil).passos
    condicoes = [*Array(receita.dig('gatilho', 'filtros')), *passos.filter_map { |passo| passo['condicao'] }]
    condicoes.flat_map { |condicao| folhas(condicao) }
  end

  def folhas(condicao)
    return [condicao] if condicao.key?('campo')

    condicao.values_at('todas', 'alguma').compact.flatten.flat_map { |filha| folhas(filha) }
  end

  def aviso(condicao, conta, quem, conhecidos)
    tipo = TIPOS.fetch(condicao.dig('campo', '$valor'))
    valor = condicao['valor'].to_s
    return if valor.empty? || operadores_de(tipo).exclude?(condicao['op'])

    conhecidos[tipo] = nomes_de(tipo, conta, *quem) unless conhecidos.key?(tipo)
    nomes = conhecidos[tipo]
    return if nomes.nil? || bate?(condicao['op'], tipo, valor, nomes)

    { 'tipo' => tipo, 'valor' => valor, 'opcoes' => nomes.first(EXEMPLOS), 'total' => nomes.size }
  end

  # Os nomes que a conta tem; nil quando quem lê não pode vê-los (o anúncio).
  def nomes_de(tipo, conta, user, account_user)
    return conta.labels.order(:title).pluck(:title) if EM_LISTA.include?(tipo)

    ::Autonomia::Automacao::NomesDeAnuncio.da_conta(conta) if ::Crm::AnuncioDeOrigem.ve_no_contexto?(user, account_user)
  end

  # Em lista o motor só casa por "contém" (o item inteiro); "igual" com lista nunca casa, e não é caso de aviso de nome.
  def operadores_de(tipo) = EM_LISTA.include?(tipo) ? PEDACO : OPERADORES

  def bate?(operador, tipo, valor, nomes)
    return nomes.include?(valor) if EM_LISTA.include?(tipo) || PEDACO.exclude?(operador)

    nomes.any? { |nome| ::Autonomia::Automacao::Condicao.contem?(nome, valor) }
  end
end
