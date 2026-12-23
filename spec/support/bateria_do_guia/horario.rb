# C27: a automação nova que só age fora do horário. Anda pela receita como se a caixa estivesse aberta e diz se ela faria
# alguma coisa: falar com o cliente por qualquer passo, etiquetar, avisar. Condição de outro assunto pode dar certo ou não,
# então os dois ramos contam.
module BateriaDoGuia::Horario
  CAMPO = 'conversa.no_horario'.freeze
  # Só esperam, leem ou abrem outros passos. Todo o resto muda algo ou fala com alguém. Esperar a caixa fechar não serve de
  # condição: a conversa que chegou às 10h receberia o aviso às 18h.
  SEM_EFEITO = %w[esperar esperar_ate decidir extrair consultar em_outro_registro repetir_lista].freeze

  module_function

  def age_com_a_caixa_aberta?(receita)
    return false if Array(receita.dig('gatilho', 'filtros')).any? { |filtro| passa(filtro) == false }

    anda(receita['passos']) == :age
  end

  # :age, :para (nada mais roda) ou nil, quando chega ao fim da lista.
  def anda(passos)
    Array(passos).each do |passo|
      fim = fim_do_passo(passo)
      return fim if fim
    end
    nil
  end

  def fim_do_passo(passo)
    case passo['tipo']
    when 'parar' then :para
    when 'se' then fim_do_se(passo)
    when *SEM_EFEITO then nos_ramos(passo)
    else :age
    end
  end

  def nos_ramos(passo)
    :age if Autonomia::Automacao::Receita.ramos(passo).any? { |ramo| anda(ramo) == :age }
  end

  def fim_do_se(passo)
    resposta = passa(passo['condicao'])
    return anda(passo[resposta ? 'entao' : 'senao']) unless resposta.nil?

    fins = [anda(passo['entao']), anda(passo['senao'])]
    return :age if fins.include?(:age)

    :para if fins == %i[para para]
  end

  # true ou false com a caixa aberta; nil quando não dá para saber.
  def passa(condicao)
    return grupo(condicao['todas'], decide: false) if condicao['todas']
    return grupo(condicao['alguma'], decide: true) if condicao['alguma']
    return unless condicao.dig('campo', '$valor') == CAMPO

    (condicao['op'] == 'igual') == (condicao['valor'].to_s == 'true')
  end

  def grupo(condicoes, decide:)
    respostas = condicoes.map { |condicao| passa(condicao) }
    return decide if respostas.include?(decide)

    respostas.include?(nil) ? nil : !decide
  end
end
