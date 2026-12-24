# O texto da resposta do Guia, lido enquanto o modelo ainda escreve (#4083).
#
# O modelo responde num JSON em que `reply` é o primeiro campo (`PromptBuilder::ANSWER_SCHEMA`), e ele chega cortado em
# qualquer ponto: no meio de uma palavra, de um `\n` ou de um emoji. Aqui sai só o texto novo, já decodificado; o que
# ainda não dá para ler espera o próximo pedaço.
class Autonomia::Guide::RespostaNoJson
  CAMPO = '"reply"'.freeze
  # `\n` tem dois caracteres; `\u00e7`, seis; um emoji são dois `\u` seguidos.
  ESCAPE = 2
  ESCAPE_UNICODE = 6
  METADE_DE_PAR = (0xD800..0xDBFF)

  def initialize
    @resto = +''
    @dentro = false
    @fim = false
  end

  # A resposta terminou: o que vem depois são os outros campos.
  def fim? = @fim

  # -> o texto novo que este pedaço trouxe ('' quando ainda não há).
  def ler(pedaco)
    return '' if @fim

    @resto << pedaco
    @dentro ||= entrar
    @dentro ? decodificar : ''
  rescue JSON::ParserError
    @fim = true
    ''
  end

  private

  # Descarta até a aspa que abre o texto de `reply`. -> se já chegou lá.
  def entrar
    campo = @resto.index(CAMPO)
    abre = campo && @resto.index('"', campo + CAMPO.length)
    return false if abre.nil?

    @resto = @resto[(abre + 1)..]
    true
  end

  def decodificar
    saida = +''
    until @resto.empty?
      case @resto[0]
      when '"'
        @fim = true
        break
      when '\\'
        tamanho = tamanho_do_escape
        break if @resto.length < tamanho

        saida << JSON.parse("\"#{@resto.slice!(0, tamanho)}\"")
      else
        saida << @resto.slice!(0, [@resto.index('\\'), @resto.index('"')].compact.min || @resto.length)
      end
    end
    saida.scrub('')
  end

  def tamanho_do_escape
    return ESCAPE unless @resto[1] == 'u'

    METADE_DE_PAR.cover?(@resto[2, 4].to_s.hex) ? ESCAPE_UNICODE * 2 : ESCAPE_UNICODE
  end
end
