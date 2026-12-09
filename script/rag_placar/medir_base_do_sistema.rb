# Linha de base da base de conhecimento (09/12/2026) — o placar de um agente semeado pelo semear_base_do_sistema.rb,
# com o que o placar da F0 não mede: se a âncora CHEGA AO MODELO depois do corte do prompt
# (`PromptBuilder.conteudo_do_trecho`: a base do sistema inteira, o resto até `SNIPPET_MAX_CHARS`), e a busca com e sem
# a busca híbrida.
#   AGENTE=12 PERGUNTAS=gabarito.yml SAIDA=/fora/do/repo [RESPOSTA=1 TETO_USD=1] \
#     script/rag_placar/ambiente.sh runner script/rag_placar/medir_base_do_sistema.rb
# - VARIANTES (padrão "hibrida,sem_hibrida"): liga ou desliga `rag_busca_hibrida` na conta antes de cada rodada da busca.
# - RESPOSTA=1: resposta e juiz (PlacarDaResposta, IA paga, para antes do TETO_USD) só na variante RESPOSTA_VARIANTE
#   (padrão: a primeira), com as perguntas de RESPOSTA_PERGUNTAS (padrão: o gabarito inteiro). A pergunta de
#   continuação (`antes:` no gabarito) vai com a pergunta anterior no histórico, como no atendimento; a busca dela segue
#   a pergunta crua, como o `RetrievalQuery` faz com uma frase que não é número nem sim/não.
# O detalhe por pergunta (trechos que chegaram, tamanhos, posições) vai para SAIDA, fora de qualquer repositório.
abort 'Só em teste' unless Rails.env.test?

agente = Autonomia::Agents::Agent.find(ENV.fetch('AGENTE'))
conta = agente.account
saida = Autonomia::Agents::PlacarDaBase.pasta_de_saida(ENV.fetch('SAIDA'))
FileUtils.mkdir_p(saida)
itens_do_gabarito = YAML.safe_load_file(ENV.fetch('PERGUNTAS')).fetch('perguntas')
perguntas = Autonomia::Agents::PlacarDaBase.perguntas_do_arquivo(ENV.fetch('PERGUNTAS'))
antes = itens_do_gabarito.to_h { |item| [item['pergunta'], item['antes']] }
tipos = itens_do_gabarito.to_h { |item| [item['pergunta'], item['tipo']] }
variantes = ENV.fetch('VARIANTES', 'hibrida,sem_hibrida').split(',').map(&:strip)
corte = Autonomia::Agents::PromptBuilder::SNIPPET_MAX_CHARS
top_k = Autonomia::Agents::Config::RETRIEVER_TOP_K

ligar_hibrida = lambda do |ligada|
  flag = Autonomia::Agents::BuscaHibrida::FLAG
  ligada ? conta.enable_features(flag) : conta.disable_features(flag)
  conta.save!
  agente.reload
end

posicao = lambda do |textos, ancoras|
  indice = textos.index { |texto| Autonomia::Agents::PlacarDaBase.contem_ancora?(texto, ancoras) }
  indice && (indice + 1)
end

taxa = ->(itens, &bloco) { itens.empty? ? nil : (itens.count(&bloco).to_f / itens.size).round(4) }
inverso = ->(lugar) { lugar ? 1.0 / lugar : 0.0 }
mrr = ->(posicoes) { posicoes.empty? ? nil : (posicoes.sum(&inverso) / posicoes.size).round(4) }

variantes.each do |variante|
  ligar_hibrida.call(variante == 'hibrida')
  placar = Autonomia::Agents::PlacarDaBase.new(agent: agente, perguntas: perguntas).medir
  itens = perguntas.map do |pergunta|
    trechos = Autonomia::Agents::Retriever.new(agent: agente).retrieve!(pergunta.texto, top_k: top_k)
    no_prompt = trechos.map { |trecho| Autonomia::Agents::PromptBuilder.conteudo_do_trecho(trecho) }
    {
      pergunta: pergunta.texto, tipo: tipos[pergunta.texto], fora: pergunta.fora,
      posicao: pergunta.fora ? nil : posicao.call(trechos.map(&:content), pergunta.ancoras),
      posicao_no_prompt: pergunta.fora ? nil : posicao.call(no_prompt, pergunta.ancoras),
      trechos: trechos.zip(no_prompt).map do |trecho, texto_no_prompt|
        { id: trecho.id, indice: trecho.chunk_index, tamanho: trecho.content.to_s.size,
          titulo: trecho.content.to_s.lines.first.to_s.strip.first(120),
          distancia: trecho.has_attribute?(:neighbor_distance) ? trecho.neighbor_distance&.to_f&.round(4) : nil,
          tem_ancora: !pergunta.fora && Autonomia::Agents::PlacarDaBase.contem_ancora?(trecho.content, pergunta.ancoras),
          ancora_no_prompt: !pergunta.fora && Autonomia::Agents::PlacarDaBase.contem_ancora?(texto_no_prompt, pergunta.ancoras) }
      end
    }
  end
  respondiveis = itens.reject { |item| item[:fora] }
  extra = {
    variante: variante, corte: corte,
    hit_no_prompt: Autonomia::Agents::PlacarDaBase::KS.index_with { |k| taxa.call(respondiveis) { |item| item[:posicao_no_prompt]&.<=(k) } },
    mrr_no_prompt: mrr.call(respondiveis.pluck(:posicao_no_prompt)),
    achou_mas_cortou: taxa.call(respondiveis) { |item| item[:posicao] && item[:posicao_no_prompt].nil? }
  }
  File.write(saida.join("placar-#{variante}.json"), JSON.pretty_generate(placar.merge(extra).merge(detalhe: itens)))
  puts JSON.generate(Autonomia::Agents::PlacarDaBase.resumo(placar).merge(extra))
end

exit unless ENV['RESPOSTA'] == '1'

variante = ENV.fetch('RESPOSTA_VARIANTE', variantes.first)
ligar_hibrida.call(variante == 'hibrida')
medidor = Autonomia::Agents::Material::MedidorDeCusto.new(teto: Float(ENV.fetch('TETO_USD')))
responder = lambda do |texto|
  historico = antes[texto].present? ? [{ role: 'user', content: antes[texto] }] : []
  Autonomia::Agents::Answerer.new(agent: agente, query: texto, history: historico,
                                  feature: Autonomia::Agents::PlacarDaResposta::FEATURE, prova: true,
                                  trust_instruction: Autonomia::Agents::Playground.como_no_atendimento?(agente)).answer
end
respondidas = ENV['RESPOSTA_PERGUNTAS'].present? ? Autonomia::Agents::PlacarDaBase.perguntas_do_arquivo(ENV['RESPOSTA_PERGUNTAS']) : perguntas
resposta = Autonomia::Agents::PlacarDaResposta.new(agent: agente, perguntas: respondidas, medidor: medidor, responder: responder).medir
File.write(saida.join("resposta-#{variante}.json"), JSON.pretty_generate(resposta))
puts JSON.generate(Autonomia::Agents::PlacarDaResposta.resumo(resposta).merge(variante: variante))
