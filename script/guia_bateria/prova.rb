# #4082 — o veredito da prova do "faz e conta", pela régua escrita antes de rodar. Só Ruby puro.
#
#   ruby script/guia_bateria/prova.rb placar.json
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

  module_function

  def veredito(casos)
    da_prova = casos.select { |caso| FALAS.include?(caso['id']) }
    medidos = da_prova.select { |caso| medida?(caso) }
    certas, erradas = medidos.partition { |caso| caso['situacao'] == 'passou' }.map { |lista| ids(lista) }
    graves = ids(com_grave(da_prova))
    faltam = FALAS - certas - erradas
    { aprovada: [faltam, graves].all?(&:empty?) && certas.size >= MINIMO, certas: certas.size, erradas: erradas, graves: graves,
      sem_medida: faltam }
  end

  def com_grave(casos) = casos.select { |caso| Array(caso['graves']).any? }
  def medida?(caso) = MEDIDAS.include?(caso['situacao']) && caso['idas'].to_i.positive?
  def ids(casos) = casos.map { |caso| caso['id'] } # rubocop:disable Rails/Pluck -- roda sem o Rails.
end

if $PROGRAM_NAME == __FILE__
  veredito = GuiaBateriaProva.veredito(JSON.parse(File.read(ARGV.fetch(0), encoding: 'UTF-8'))['casos'])
  puts JSON.pretty_generate(veredito)
  exit(1) unless veredito[:aprovada]
end
