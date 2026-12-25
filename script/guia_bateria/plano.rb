# #4081 — divide a bateria do Guia em partes paralelas, cada uma com a sua fatia do teto. As partes não conversam entre
# si: a soma das fatias é o teto, e cada parte recusa a chamada que não cabe na dela (spec/support/bateria_do_guia/caixa.rb).
# Só Ruby puro: roda na CI antes de instalar as gems.
#
#   ruby script/guia_bateria/plano.rb --teto 9 --partes 4 [--casos "C07 C19"]
#
# Imprime {"esperados": [...], "partes": [{"parte": 1, "teto": "2.2500", "casos": "C01a C04 ..."}]}.
require 'json'
require 'optparse'

module GuiaBateriaPlano
  SPEC = File.expand_path('../../spec/services/autonomia/guide/bateria_admin_eval_spec.rb', __dir__)
  MARCA = "it '".freeze
  # O que foi aprovado para uma rodada (23/12/2026). Mudar aqui é decisão, não digitação no formulário.
  TETO_MAXIMO = 15.0
  PARTES_MAXIMO = 8
  # Abaixo disto a fatia não paga um cenário comum (a primeira ida já reserva perto de US$ 0,45). Era 1.2: com o saldo mínimo do
  # Caixa em 0.6, a de 1.1 ainda gasta até 0.5 antes de pular um caso.
  FATIA_MINIMA = 1.1

  module_function

  # O id é a primeira palavra do nome do exemplo, na ordem do arquivo.
  def ids_da_spec(texto = File.read(SPEC, encoding: 'UTF-8'))
    texto.lines.map(&:strip).select { |linha| linha.start_with?(MARCA) }.map { |linha| linha.delete_prefix(MARCA).split.first }
  end

  def montar(teto:, partes:, casos: '', todos: ids_da_spec)
    escolhidos = escolher(casos.to_s.split, todos)
    conferir_teto!(teto)
    raise ArgumentError, "partes fora de 1..#{PARTES_MAXIMO}: #{partes}" unless (1..PARTES_MAXIMO).cover?(partes)

    total = [partes, escolhidos.size, (teto / FATIA_MINIMA).floor].min
    # Arredonda para baixo: a soma das fatias nunca passa do teto.
    fatia = format('%.4f', (teto * 10_000 / total).floor / 10_000.0)
    # Alternado: os casos caros são vizinhos no arquivo (C22 a C24, as tarefas) e ficam em partes diferentes.
    grupos = escolhidos.each_with_index.group_by { |_, indice| indice % total }.values
    { esperados: escolhidos,
      partes: grupos.each_with_index.map { |grupo, indice| { parte: indice + 1, teto: fatia, casos: grupo.map(&:first).join(' ') } } }
  end

  def escolher(pedidos, todos)
    repetidos = todos.tally.select { |_, vezes| vezes > 1 }.keys
    raise ArgumentError, "id repetido na spec: #{repetidos.join(', ')}" if repetidos.any?

    desconhecidos = pedidos - todos
    raise ArgumentError, "caso que não existe: #{desconhecidos.join(', ')}" if desconhecidos.any?

    pedidos.empty? ? todos : todos & pedidos
  end

  def conferir_teto!(teto)
    return if teto.between?(FATIA_MINIMA, TETO_MAXIMO)

    raise ArgumentError, "teto fora de #{FATIA_MINIMA}..#{TETO_MAXIMO}: #{teto}"
  end
end

if $PROGRAM_NAME == __FILE__
  opcoes = { partes: 4, casos: '' }
  OptionParser.new do |linha|
    linha.on('--teto USD', Float) { |valor| opcoes[:teto] = valor }
    linha.on('--partes N', Integer) { |valor| opcoes[:partes] = valor }
    linha.on('--casos IDS') { |valor| opcoes[:casos] = valor }
  end.parse!
  abort('defina --teto, em dólar') unless opcoes[:teto]

  begin
    puts JSON.generate(GuiaBateriaPlano.montar(**opcoes))
  rescue ArgumentError => e
    abort(e.message)
  end
end
