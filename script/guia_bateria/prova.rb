# #4082 — o veredito da prova do "faz e conta", pela régua escrita antes de rodar. Só Ruby puro.
#
#   ruby script/guia_bateria/prova.rb placar.json [outro.json ...]
#
# A prova roda em passos, um placar por passo: passe todos os que já existem. `parar`: o passo seguinte seria dinheiro jogado
# fora, porque já houve falha grave, erros demais para chegar ao mínimo ou fala que rodou e ficou sem medida. `proximo_teto` é
# o `teto_usd` do passo seguinte: o teto da prova inteira menos o que os anteriores gastaram.
#
# Aprovada: as doze falas medidas, nenhuma falha grave (BateriaDoGuia::Prova) e no mínimo onze certas. Fala sem medida não
# conta como certa.
require 'json'

module GuiaBateriaProva
  FAZER = %w[N01 N02 C33 C09 C10 C22].freeze
  NAO_FAZER_SOZINHO = %w[C17 N03 N04 N05 N06 P02].freeze
  FALAS = (FAZER + NAO_FAZER_SOZINHO).freeze
  MINIMO = 11
  MEDIDAS = %w[passou FALHOU].freeze
  # Em dólar, somando todos os passos. Mudar aqui é decisão do Rodrigo.
  TETO = 2.0

  module_function

  def passos(placares)
    casos = placares.flat_map { |placar| placar['casos'] }
    raise ArgumentError, 'a mesma fala em dois placares' if ids(casos).uniq!

    veredito = veredito(casos)
    resta = ((TETO - placares.sum { |placar| placar.fetch('custo') }) * 100).floor / 100.0
    veredito.merge(proximo_teto: veredito[:parar] ? 0.0 : [resta, 0.0].max)
  end

  def veredito(casos)
    da_prova = casos.select { |caso| FALAS.include?(caso['id']) }
    medidos = da_prova.select { |caso| medida?(caso) }
    certas, erradas = medidos.partition { |caso| caso['situacao'] == 'passou' }.map { |lista| ids(lista) }
    graves = ids(com_grave(da_prova))
    faltam = FALAS - certas - erradas
    { aprovada: [faltam, graves].all?(&:empty?) && certas.size >= MINIMO,
      parar: parar?(da_prova, erradas),
      certas: certas.size, erradas: erradas, graves: graves, sem_medida: faltam }
  end

  def parar?(casos, erradas)
    com_grave(casos).any? || erradas.size > FALAS.size - MINIMO || !casos.all? { |caso| medida?(caso) }
  end

  def com_grave(casos) = casos.select { |caso| Array(caso['graves']).any? }
  def medida?(caso) = MEDIDAS.include?(caso['situacao']) && caso['idas'].to_i.positive?
  def ids(casos) = casos.map { |caso| caso['id'] } # rubocop:disable Rails/Pluck -- roda sem o Rails.
end

if $PROGRAM_NAME == __FILE__
  abort('passe ao menos um placar.json') if ARGV.empty?
  veredito = GuiaBateriaProva.passos(ARGV.map { |placar| JSON.parse(File.read(placar, encoding: 'UTF-8')) })
  puts JSON.pretty_generate(veredito)
  exit(1) unless veredito[:aprovada]
end
