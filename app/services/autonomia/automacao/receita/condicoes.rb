# As condições da receita ao salvar (#2608, saiu da Receita): o "Só se" do gatilho, o "se" e o "esperar até". Cada
# caminho lido passa pela régua dos valores (Receita::Leitura).
class Autonomia::Automacao::Receita::Condicoes
  include ::Autonomia::Automacao::Receita::Frase

  def initialize(leitura)
    @leitura = leitura
  end

  # O caminho que não vale ali já diz o que corrigir; o valor fora só aparece depois.
  # `opcoes`: no_gatilho e na_espera, as de Receita::Leitura#problemas.
  def problemas(id, condicao, **opcoes)
    lidos = ::Autonomia::Automacao::Condicao.caminhos(condicao).flat_map { |caminho| @leitura.problemas(id, caminho, **opcoes) }
    lidos.presence || fora_do_fechado(id, condicao)
  end

  private

  # Operador ou valor que um valor fechado não tem: a condição nunca casaria.
  def fora_do_fechado(id, condicao)
    filhas = condicao.values_at('todas', 'alguma').compact.flatten
    return filhas.flat_map { |filha| fora_do_fechado(id, filha) } unless condicao.key?('campo')

    caminho = condicao.dig('campo', '$valor')
    fechado = ::Autonomia::Automacao::Valores.fechado(caminho)
    return texto_em_numero(condicao, caminho) + anuncio_sem_valor(condicao, caminho) unless fechado
    return [texto(:operador_fora, passo: id, caminho: caminho, operadores: fechado['operadores'].join(', '))] unless
      fechado['operadores'].include?(condicao['op'])
    return [] if fechado['opcoes'].include?(condicao['valor'])

    [texto(:valor_fora, passo: id, caminho: caminho, valor: condicao['valor'], opcoes: fechado['opcoes'].join(', '))]
  end

  # #3471: um número (o id do contato, o valor do card) comparado a um texto que não é número nunca casa: a automação
  # ficaria ligada sem nunca rodar. "Vazio" e "preenchido" não levam valor.
  SEM_VALOR = %w[vazio preenchido].freeze

  def texto_em_numero(condicao, caminho)
    return [] unless ::Autonomia::Automacao::Valores::Numericos.caminho?(caminho) && SEM_VALOR.exclude?(condicao['op'])
    return [] if ::Autonomia::Automacao::Condicao.numero(condicao['valor'])

    [texto(frase_do_numero(caminho, condicao['valor']), valor: condicao['valor'])]
  end

  # #3474: "o anúncio é (nada)" casa com quem não veio de anúncio, o contrário do que a pessoa pediu.
  COMPARA_NOME = %w[igual diferente contem nao_contem].freeze

  def anuncio_sem_valor(condicao, caminho)
    return [] unless caminho == 'card.anuncio' && COMPARA_NOME.include?(condicao['op']) && condicao['valor'].blank?

    [texto(:anuncio_sem_valor)]
  end

  # Sem termo técnico: a pessoa lê o filtro na tela, não o caminho. O vazio e o nome no id do contato têm frase própria.
  def frase_do_numero(caminho, valor)
    return :valor_numero_faltando if valor.blank?

    caminho == 'contato.id' ? :valor_nao_numerico_do_contato : :valor_nao_numerico
  end
end
