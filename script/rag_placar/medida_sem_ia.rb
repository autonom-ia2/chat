# Medida sem IA (#3536): o corte de hoje (Chunker sobre o texto) contra o corte pela estrutura (CortePorSecao sobre os
# blocos), na mesma base. Sem Rails, sem banco e sem chave: carrega só os leitores e o corte, com conta e agente falsos.
#
#   bundle exec ruby script/rag_placar/medida_sem_ia.rb "$PWD" docx:docx.docx md:md.md json:json.json
#
# Cada par é tipo:arquivo dentro de script/rag_placar/bases, ou tipo:/caminho/absoluto. Imprime, para cada lado, os trechos de seção e os de item,
# o tamanho médio, mínimo e máximo e quantos trechos se repetem. Não imprime o texto da base.
require 'bundler/setup'
require 'active_support'
require 'active_support/core_ext'
require 'active_model'
require 'nokogiri'
require 'zip'
require 'commonmarker'
require 'json'
require 'zeitwerk'

RAIZ = ARGV.shift
loader = Zeitwerk::Loader.new
loader.push_dir(File.join(RAIZ, 'app/services'))
loader.inflector.inflect('json' => 'Json', 'url_guard' => 'UrlGuard')
loader.setup
# Sem os modelos: o leitor de site (#3541) lê o teto de arquivo do modelo da fonte.
Autonomia::Agents.const_set(:Source, Class.new { const_set(:MAX_FILE_BYTES, 25 * 1024 * 1024) })

# RAG_LINHAS_POR_TRECHO=<n>: o mesmo botão do ingerir.rb (#3536).
if (linhas = ENV['RAG_LINHAS_POR_TRECHO'].presence)
  planilha = Autonomia::Agents::Knowledge::Processors::PlanilhaBlocos
  planilha.send(:remove_const, :LINHAS_POR_TRECHO)
  planilha.const_set(:LINHAS_POR_TRECHO, Integer(linhas))
end

Conta = Struct.new(:ligada) { def feature_enabled?(_) = ligada }
Agente = Struct.new(:nome) do
  def instrucao_mantida? = false
  def config = {}
end
Arquivo = Struct.new(:bytes) do
  def attached? = true
  def download = bytes.dup
end
Fonte = Struct.new(:reference, :source_type, :file, :account, :agent, :blocos, keyword_init: true)

def ler(caminho, tipo, ligada)
  fonte = Fonte.new(reference: File.basename(caminho), source_type: tipo, file: Arquivo.new(File.binread(caminho)),
                    account: Conta.new(ligada), agent: Agente.new('medida'))
  texto = Autonomia::Agents::Knowledge::Processors::Dispatcher.for(fonte).extract
  [texto, fonte.blocos]
end

def de_item?(trecho) = trecho.dig(:metadata, :material_type) == 'item'

def resumo(trechos)
  secao = trechos.reject { |trecho| de_item?(trecho) }
  tamanhos = secao.map { |trecho| trecho[:text].size }
  { secao: secao.size, item: trechos.size - secao.size, medio: tamanhos.sum / [tamanhos.size, 1].max,
    minimo: tamanhos.min, maximo: tamanhos.max, repetidos: secao.size - secao.pluck(:text).uniq.size }
end

ARGV.each do |par|
  tipo, nome = par.split(':')
  caminho = nome.start_with?('/') ? nome : File.join(RAIZ, 'script/rag_placar/bases', nome)
  texto, = ler(caminho, tipo, false)
  antes = Autonomia::Agents::Knowledge::Chunker.new(texto, source_type: tipo).chunks_with_metadata
  _, blocos = ler(caminho, tipo, true)
  depois = Autonomia::Agents::Knowledge::CortePorSecao.new(blocos, documento: File.basename(nome, '.*')).trechos
  puts "== #{tipo} (#{texto.size} caracteres)"
  puts "antes:  #{resumo(antes)}"
  puts "depois: #{resumo(depois)}"
  puts "  títulos antes: #{antes.filter_map { |trecho| trecho.dig(:metadata, :section_heading) }.uniq.size}, " \
       "caminhos depois: #{depois.map { |trecho| trecho.dig(:metadata, :caminho) }.uniq.size}"
end
