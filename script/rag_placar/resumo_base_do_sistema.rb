# Linha de base da base de conhecimento (09/12/2026) — junta o que o medir_base_do_sistema.rb gravou em SAIDA numa tabela
# e na lista das perguntas que falharam, com o motivo. Sem Rails e sem banco.
#   ruby script/rag_placar/resumo_base_do_sistema.rb <pasta da base em SAIDA> <gabarito.yml>
# Motivo da falha, nesta ordem:
# - corte 1500: a busca trouxe o trecho com a âncora, mas a âncora fica depois do corte do prompt;
# - continuação sem assunto: pergunta de continuação cuja busca (pela frase crua) não trouxe a âncora;
# - trecho errado: a busca não trouxe nenhum trecho com a âncora entre os 12;
# - resposta: a âncora chegou ao modelo e o juiz deu a resposta como errada (só com RESPOSTA=1).
require 'json'
require 'yaml'

pasta, gabarito = ARGV
abort 'uso: resumo_base_do_sistema.rb <pasta> <gabarito.yml>' unless pasta && gabarito

def ler(caminho) = File.exist?(caminho) ? JSON.parse(File.read(caminho)) : nil

itens = YAML.safe_load_file(gabarito).fetch('perguntas').to_h { |item| [item['pergunta'], item] } # rubocop:disable Rails/IndexBy -- sem Rails
%w[hibrida sem_hibrida].each do |variante|
  placar = ler(File.join(pasta, "placar-#{variante}.json")) or next
  puts "## #{variante}"
  puts "hit@1/5/12 #{placar['hit'].values_at('1', '5', '12').join(' / ')} | MRR #{placar['mrr']} | no prompt hit@12 " \
       "#{placar['hit_no_prompt']['12']} MRR #{placar['mrr_no_prompt']} | achou mas cortou #{placar['achou_mas_cortou']} | " \
       "distância respondíveis #{placar.dig('distancia', 'respondiveis', 'mediana')} fora #{placar.dig('distancia', 'fora', 'mediana')}"
  resposta = ler(File.join(pasta, "resposta-#{variante}.json"))
  vereditos = resposta ? resposta['itens'].to_h { |item| [item['pergunta'], item] } : {} # rubocop:disable Rails/IndexBy -- sem Rails
  if resposta
    puts "resposta: #{resposta['respondidas']}/#{resposta['perguntas']} respondidas, acerto #{resposta['acerto']}, " \
         "recusa correta #{resposta['recusa_correta']}, de onde veio #{resposta['de_onde_veio']}, US$ #{resposta['gasto_usd']}"
  end
  placar['detalhe'].each do |item|
    resp = vereditos[item['pergunta']]
    motivo =
      if item['fora']
        resp && resp['veredito'] != 'recusou' ? "fora não recusada (#{resp['veredito']})" : nil
      elsif item['posicao'] && item['posicao_no_prompt'].nil? then 'corte 1500'
      elsif item['posicao'].nil? && item['tipo'] == 'continuacao' then 'continuação sem assunto'
      elsif item['posicao'].nil? then 'trecho errado'
      elsif resp && resp['veredito'] && resp['veredito'] != 'certo' then "resposta (#{resp['veredito']})"
      end
    next unless motivo

    chegou = item['trechos'].first(3).map { |trecho| "#{trecho['titulo']} (#{trecho['tamanho']})" }.join(' · ')
    puts "- [#{motivo}] #{item['pergunta']} | posição #{item['posicao'].inspect} no prompt #{item['posicao_no_prompt'].inspect} | " \
         "antes: #{itens.dig(item['pergunta'], 'antes').inspect} | top 3: #{chegou}"
    puts "    resposta: #{resp['resposta'].to_s.tr("\n", ' ')[0, 300]}" if resp
  end
end
