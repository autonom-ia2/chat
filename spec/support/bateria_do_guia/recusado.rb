# Por que uma ação do Guia foi recusada (#4081). Em 23/12/2026 a automação do C22 foi recusada na primeira tentativa nas
# duas rodadas, e o placar não dizia qual campo estava errado.
#
# Só o código e o campo ("POST autonomia/automacoes: enum /receita/passos/0/tipo"), nunca o valor: o placar fica num
# artefato público. O Guia lê a mesma recusa de sempre: aqui só se anota.
module BateriaDoGuia::Recusado
  module_function

  # Só quando a avaliação paga está ligada, junto do Caixa: vale para o processo inteiro.
  def ligar!
    Autonomia::Guide::Formatos::PorDentro.prepend(PorDentro)
    Autonomia::Guide::Formatos::Conferencia.prepend(Corpo)
    Autonomia::Guide::RecusaDaPlataforma.prepend(Plataforma)
    Autonomia::Guide::Acoes.prepend(Acao)
    Autonomia::Agents::Tools::Native::GuiaExecucao.prepend(Ferramenta)
    Autonomia::Agents::Tools::Native::GuiaAcao.prepend(Ferramenta)
  end

  def anotar(acao, *codigos)
    lista << "#{acao}: #{codigos.compact_blank.join('; ')}"
  end

  # As recusas desde a última colheita, na ordem.
  def colher!
    lista.shift(lista.size)
  end

  def lista
    @lista ||= []
  end

  # Dentro dos campos JSON: o código do esquema (enum, required com as chaves que faltam) e o caminho. Anotados à parte: o
  # problema que o Guia lê não muda.
  module PorDentro
    def codigos
      problemas
      Array(@codigos).uniq
    end

    private

    def pelo_esquema(...)
      @erros = []
      super.tap { |problemas| com_codigo(problemas, RamoCerto.new(@erros).codigos) }
    end

    def explicar(erro)
      @erros << erro
      super
    end

    def fora_da_lista(...) = super.tap { |problemas| com_codigo(problemas, ['enum'] * problemas.size) }

    def da_conta(...) = super.tap { |problemas| com_codigo(problemas, ['fora_da_conta'] * problemas.size) }

    def com_codigo(problemas, codigos)
      (@codigos ||= []).concat(problemas.zip(codigos).filter_map { |problema, codigo| "#{codigo} #{problema[:caminho]}" if codigo })
    end
  end

  # Um passo errado da receita é comparado com os 30 tipos de passo, e cada tipo reclama de tudo: uma chave errada dá 179
  # problemas. Fica só o que o tipo dele reclamou; dos outros, o código é nil. Com o tipo inventado, fica o tipo.
  class RamoCerto
    TIPO = '/tipo'.freeze

    def initialize(erros)
      @erros = erros
      @de_tipo = erros.select { |erro| erro['type'] == 'const' && erro['data_pointer'].end_with?(TIPO) }
      @passos = @de_tipo.map { |erro| erro['data_pointer'].delete_suffix(TIPO) }.uniq
      @errados = @de_tipo.to_set { |erro| [erro['data_pointer'].delete_suffix(TIPO), ramo(erro)] }
    end

    def codigos
      @erros.map do |erro|
        next [erro['type'], *erro.dig('details', 'missing_keys')].join(' ') if certos.include?(erro)

        'tipo_de_passo' if @de_tipo.include?(erro) && tipo_inventado?(passo(erro))
      end
    end

    private

    def certos
      @certos ||= @erros.reject { |erro| @errados.include?([passo(erro), ramo(erro)]) }
    end

    # Nenhum tipo aceitou o passo: o próprio tipo é que não existe.
    def tipo_inventado?(passo) = certos.none? { |erro| erro['data_pointer'].start_with?(passo) }

    # O passo mais de dentro em que o erro caiu.
    def passo(erro) = @passos.select { |passo| erro['data_pointer'].start_with?("#{passo}/") || erro['data_pointer'] == passo }.max_by(&:size)

    # "/definitions/passo/oneOf/3/properties/tipo" -> "3", o tipo de passo que reclamou.
    def ramo(erro)
      partes = erro['schema_pointer'].split('/')
      partes.rindex('oneOf')&.then { |indice| partes[indice + 1] }
    end
  end

  # O corpo que não bate com o formato, antes de sair para a plataforma.
  module Corpo
    def conferida!
      super
    rescue Autonomia::Guide::Acoes::CorpoForaDoFormato
      BateriaDoGuia::Recusado.anotar(@acao, *codigos)
      raise
    end

    private

    # Na lista e no obrigatório, o texto da conferência traz o nome do campo antes e depois dos dois-pontos.
    def codigos
      [('sem_corpo' if sem_corpo), ("desconhecido #{desconhecidas.join(' ')}" if desconhecidas_recusadas),
       *fora_da_lista.map { |texto| "enum #{texto.split(':').first}" }, ("required #{faltando.split(': ').last}" if faltando),
       *dentro.codigos]
    end
  end

  # A ação que não existe, a que falta id no caminho e a que o papel não permite: o código é a chave da frase.
  module Acao
    def conferir!(acao, dados) = com_motivo(acao) { super }

    def descrever(acao, dados) = com_motivo(acao) { super }

    # A plataforma respondeu com recusa (já anotada) ou a chamada quebrou no caminho.
    def executar(acao, dados)
      antes = BateriaDoGuia::Recusado.lista.size
      super.tap do |resultado|
        BateriaDoGuia::Recusado.anotar(acao, 'quebrou') if !resultado.ok && BateriaDoGuia::Recusado.lista.size == antes
      end
    end

    private

    def com_motivo(acao)
      @frase = nil
      yield
    rescue Autonomia::Guide::Acoes::CorpoForaDoFormato
      raise
    rescue Autonomia::Guide::Acoes::Recusada
      BateriaDoGuia::Recusado.anotar(acao, @frase || 'so_na_tela')
      raise
    end

    def traduzir(chave, **valores)
      @frase = [chave, valores[:campo]].compact.join(' ')
      super
    end
  end

  module Plataforma
    def resultado
      BateriaDoGuia::Recusado.anotar(@acao, "plataforma #{[@resposta.codigo, *campos].join(' ')}")
      super
    end

    private

    # Os campos que o modelo recusou, o caminho de cada problema da receita ("/passos/0/tipo: …") ou o código do erro. A
    # mensagem fica de fora: pode citar o valor.
    def campos
      dados = JSON.parse(@resposta.corpo.to_s)
      return [] unless dados.is_a?(Hash)

      caminhos = Array(dados['problemas']).map(&:to_s).select { |texto| texto.start_with?('/') }.map { |texto| texto.split(':').first }
      [*dados['attributes'], *caminhos, (dados['error']['code'] if dados['error'].is_a?(Hash))].compact
    rescue JSON::ParserError
      []
    end
  end

  # O que a ferramenta recusa sozinha: id que ele não leu, e a porta trocada entre fazer e propor.
  module Ferramenta
    private

    def sem_leitura(nao_lidos) = anotando("sem_leitura #{nao_lidos.keys.join(' ')}") { super }

    def sem_volta(acao) = anotando('pede_confirmacao') { super }

    def tem_volta = anotando('tem_desfazer') { super }

    def anotando(codigo)
      BateriaDoGuia::Recusado.anotar(@params['acao'], codigo)
      yield
    end
  end
end
