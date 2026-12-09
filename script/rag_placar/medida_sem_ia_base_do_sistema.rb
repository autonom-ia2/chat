# Linha de base da base de conhecimento (09/12/2026) — medida SEM IA, sem Rails e sem banco: para cada pergunta do
# gabarito, os trechos da base que contêm a âncora (o mesmo corte da semeadura: um trecho por bloco `### `), o tamanho
# deles, onde a âncora termina e se ela sobrevive ao corte do prompt (`PromptBuilder::SNIPPET_MAX_CHARS`, 1.500).
#   ruby script/rag_placar/medida_sem_ia_base_do_sistema.rb <gabarito.yml> <arquivo.md|pasta com .md> [corte]
#   bin/rails runner script/rag_placar/medida_sem_ia_base_do_sistema.rb ...   (o corte novo, #3570)
# Imprime uma linha por pergunta e o resumo. Âncora comparada como no placar (`PlacarDaBase.contem_ancora?`): sem
# maiúscula, sem acento e com os espaços juntos.
require 'yaml'
require 'json'

gabarito, origem, corte = ARGV
abort 'uso: medida_sem_ia_base_do_sistema.rb <gabarito.yml> <arquivo.md|pasta> [corte]' unless gabarito && origem
CORTE = Integer(corte || 1500)

def normalizar(texto)
  texto.to_s.unicode_normalize(:nfd).delete('̀-ͯ').downcase.split.join(' ')
end

# O corte de `Contratados::Base.blocos` e de `Guide::Seed#split_flows`: o texto antes do primeiro `### ` fica fora.
def blocos(texto)
  blocos = []
  texto.each_line do |linha|
    if linha.start_with?('### ')
      blocos << +linha
    elsif blocos.any?
      blocos.last << linha
    end
  end
  blocos.map(&:strip)
end

arquivos = File.directory?(origem) ? Dir.glob(File.join(origem, '*.md')) : [origem]
# #3570: rodado pelo `rails runner`, o corte é o da semeadura de hoje (`CorteDaBaseDoSistema`, com as linhas fixas do Guia
# quando o arquivo é um guia-produto.md); em Ruby puro, o de antes (um trecho por bloco), o da linha de base.
def trechos_do(arquivo)
  texto = File.read(arquivo)
  return blocos(texto) unless defined?(Rails)

  trechos = if File.basename(arquivo) == 'guia-produto.md'
              Autonomia::Guide::TrechosDoGuia.de(texto)
            else
              Autonomia::Agents::Knowledge::CorteDaBaseDoSistema.new(texto).trechos
            end
  trechos.pluck(:text)
end
trechos = arquivos.flat_map { |arquivo| trechos_do(arquivo).map { |texto| { arquivo: File.basename(arquivo), texto: texto } } }

# O menor prefixo do trecho que já contém a âncora: onde ela termina, em caracteres do trecho original.
def fim_da_ancora(texto, ancora)
  alvo = normalizar(ancora)
  baixo = 1
  alto = texto.size
  while baixo < alto
    meio = (baixo + alto) / 2
    normalizar(texto[0, meio]).include?(alvo) ? alto = meio : baixo = meio + 1
  end
  baixo
end

linhas = YAML.safe_load_file(gabarito).fetch('perguntas').reject { |item| item['fora'] }.map do |item|
  achados = Array(item['ancoras']).flat_map do |ancora|
    trechos.each_with_index.filter_map do |trecho, indice|
      next unless normalizar(trecho[:texto]).include?(normalizar(ancora))

      fim = fim_da_ancora(trecho[:texto], ancora)
      { indice: indice, arquivo: trecho[:arquivo], titulo: trecho[:texto].lines.first.strip[4, 80], tamanho: trecho[:texto].size,
        fim_da_ancora: fim, sobrevive: fim <= CORTE }
    end
  end
  { pergunta: item['pergunta'], tipo: item['tipo'], achados: achados,
    sobrevive: achados.any? { |achado| achado[:sobrevive] }, sem_trecho: achados.empty? }
end

linhas.each do |linha|
  melhor = linha[:achados].min_by { |achado| achado[:fim_da_ancora] }
  detalhe = melhor ? "#{melhor[:arquivo]}##{melhor[:indice]} tam=#{melhor[:tamanho]} fim=#{melhor[:fim_da_ancora]}" : 'SEM TRECHO'
  puts "#{linha[:sobrevive] ? 'ok   ' : 'CORTA'} #{linha[:tipo].to_s.ljust(20)} #{detalhe.ljust(48)} #{linha[:pergunta]}"
end

tamanhos = trechos.map { |trecho| trecho[:texto].size }.sort
resumo = {
  trechos: trechos.size, mediana: tamanhos[tamanhos.size / 2], p90: tamanhos[(tamanhos.size * 0.9).floor], maximo: tamanhos.max,
  acima_do_corte: tamanhos.count { |tamanho| tamanho > CORTE }, respondiveis: linhas.size,
  ancora_sobrevive: linhas.count { |linha| linha[:sobrevive] }, ancora_cortada: linhas.count { |linha| !linha[:sobrevive] && !linha[:sem_trecho] },
  ancora_sem_trecho: linhas.count { |linha| linha[:sem_trecho] },
  trecho_da_ancora_acima_do_corte: linhas.count { |linha| linha[:achados].any? { |achado| achado[:tamanho] > CORTE } }
}
puts JSON.generate(resumo)
