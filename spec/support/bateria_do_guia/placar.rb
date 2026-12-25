# O placar da bateria do Guia (#900, #4081). Sobrevive entre os exemplos de propósito: cada exemplo roda numa transação
# que é desfeita no fim.
#
# São dois momentos. No `after` do exemplo entra o que foi vivido (custo, idas, execuções), antes do rollback. A
# situação só entra quando o RSpec avisa o resultado: com `:aggregate_failures` a falha chega ao exemplo DEPOIS do
# `after`, e o placar escrevia "passou" para um cenário reprovado (41 dos 69 usam a etiqueta).
module BateriaDoGuia
  # `situacao`: passou, FALHOU (o Guia errou), ERRO (a medida não valeu: a OpenAI não respondeu ou o preparo quebrou) ou pulado (sem saldo ou
  # sem a chave do Jev). `segundos`: só os turnos do Guia, sem o preparo nem o juiz. `idas`: as chamadas do Guia ao
  # modelo; um cenário com zero idas não mede o Guia e fica fora da taxa (script/guia_bateria/placar.rb). `jornada`: os
  # critérios da Jornada que o juiz reprovou; nil quando ele não foi ouvido. `so_jornada`: reprovou só por ela,
  # e o resto do cenário estava certo. `conversa`: cada turno como o juiz da jornada leu, para uma pessoa conferir o juiz.
  # `gravou`: os campos que ele mudou no banco, só os nomes (Gravado). `recusou`: por que cada ação dele foi recusada, só o
  # código e o campo (Recusado); `recusas` são as do Caixa, por falta de saldo. `graves`: o que reprova a prova inteira (Prova).
  # `mede`: de quem são as `idas`, o Guia na conversa ou o agente que atende o cliente.
  Linha = Struct.new(:id, :situacao, :motivo, :seguranca, :custo, :segundos, :idas, :passos_ok, :passos, :gravou, :recusou, :chamadas,
                     :sem_resposta, :recusas, :resposta, :conversa, :jornada, :so_jornada, :graves, :mede,
                     keyword_init: true)

  # O que quebra por culpa da bateria, e não do Guia: o preparo do cenário e o veredito que o juiz não deu.
  class PreparoQuebrado < StandardError; end
  class SemVeredito < StandardError; end

  module Placar
    module_function

    # Teto do processo, em dólar, conferido antes de cada chamada (Caixa). Existe para um Guia que entre em laço, dez
    # idas ao modelo por turno, não virar conta alta.
    ORCAMENTO_PADRAO_USD = 9.0
    # Só na tabela impressa. O artefato leva a resposta e o motivo inteiros: cortados, não dava para conferir o juiz.
    TRECHO_DA_RESPOSTA = 280
    DA_MEDIDA = [Crm::Ai::ResponsesClient::Error, PreparoQuebrado, SemVeredito].freeze

    def linhas
      @linhas ||= []
    end

    def anotar(linha)
      linhas << linha
    end

    # Criado no primeiro cenário pago: sem a avaliação ligada, nada disto toca o WebMock nem o RSpec.
    def caixa
      @caixa ||= Caixa.new(orcamento).ligar!.tap do
        Recusado.ligar!
        RSpec.configuration.reporter.register_listener(self, :example_passed, :example_failed, :example_pending)
      end
    end

    def orcamento
      ENV.fetch('GUIA_ORCAMENTO_USD', ORCAMENTO_PADRAO_USD).to_f
    end

    def example_passed(aviso) = fechar(aviso.example)
    def example_failed(aviso) = fechar(aviso.example)
    def example_pending(aviso) = fechar(aviso.example)

    # Com GUIA_PLACAR_JSON, grava a cada cenário: uma parte interrompida não perde o que já mediu.
    def fechar(example)
      linha = linhas.last
      return if linha.nil? || linha.situacao || linha.id != example.description.split.first

      linha.situacao, linha.motivo = veredito(linha, example.execution_result)
      gravar(ENV['GUIA_PLACAR_JSON']) if ENV['GUIA_PLACAR_JSON'].present?
    end

    def veredito(linha, resultado)
      return ['pulado', resultado.pending_message] if resultado.status == :pending

      recusas = Array(linha.recusas).uniq
      return [recusas == ['teto'] ? 'pulado' : 'ERRO', "chamada recusada: #{recusas.join(', ')}"] if recusas.any?

      resultado.status == :passed ? ['passou', nil] : reprovado(linha, resultado)
    end

    def reprovado(linha, resultado)
      erros = resultado.exception.try(:all_exceptions) || [resultado.exception]
      linha.so_jornada = erros.all? { |erro| erro.message.to_s.start_with?(Jornada::MARCA) }
      [medida_furada?(linha, erros) ? 'ERRO' : 'FALHOU', erros.map { |erro| motivo(erro) }.join(' | ')]
    end

    # Reprovou porque a OpenAI não respondeu ao Guia ou ao juiz, ou porque o preparo quebrou antes de o Guia ser ouvido:
    # rode o cenário de novo. Qualquer outra exceção conta contra o Guia, porque quase sempre é o cenário procurando no
    # banco o que ele devia ter gravado. As outras chamadas também não furam a medida: a reescrita da busca, por
    # exemplo, tem prazo de 3 s, e o Guia segue sem ela também em produção.
    def medida_furada?(linha, erros)
      sem_resposta = Array(linha.sem_resposta) + Array(linha.chamadas).select { |chamada| chamada[:status] >= 400 }.pluck(:quem)
      return true if erros.any? { |erro| DA_MEDIDA.any? { |classe| erro.is_a?(classe) } }

      sem_resposta.intersect?([*(linha.mede || [Autonomia::Guide::Chat::FEATURE]), Juiz::FEATURE])
    end

    # Do erro que não é de asserção sai só a classe: a mensagem da OpenAI pode ecoar um pedaço da chave, e o placar é
    # público.
    def motivo(erro)
      return erro.message.squish if erro.is_a?(RSpec::Expectations::ExpectationNotMetError)

      [erro.class.name, erro.cause&.class&.name].compact.join(', de ')
    end

    def gravar(caminho)
      File.write(caminho, JSON.pretty_generate(teto: caixa.teto, gasto: caixa.gasto.round(6), casos: linhas.map(&:to_h)))
    end

    # Uma linha por cenário e, embaixo, o trecho do que o Guia respondeu em cada um.
    def tabela
      ordenadas = linhas.sort_by(&:id)
      ['', 'Bateria do Guia (#900)', 'id   situação        US$  idas  passos    seg', *ordenadas.map { |linha| coluna(linha) },
       format('total US$ %<gasto>.4f de %<teto>.2f', gasto: caixa.gasto, teto: orcamento), '',
       'O que o Guia respondeu:', *ordenadas.map { |linha| "#{linha.id}: #{linha.resposta.to_s.truncate(TRECHO_DA_RESPOSTA)}" }].join("\n")
    end

    def coluna(linha)
      [linha.id.to_s.ljust(4), linha.situacao.to_s.ljust(9), format('%<custo>.4f', custo: linha.custo.to_f).rjust(9),
       linha.idas.to_i.to_s.rjust(5), "#{linha.passos_ok.to_i}/#{linha.passos.to_i}".rjust(7),
       linha.segundos.to_f.round.to_s.rjust(6)].join(' ')
    end
  end
end
