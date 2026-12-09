# Os fluxos da tela em que a pessoa está, para o Guia receber sempre.
#
# A busca do Guia usa o texto do pedido. Pedido longo e cheio de palavras de outro assunto
# ("lead", "contato", "empresa") trazia os fluxos da Prospecção e deixava de fora o da própria
# tela: na tela de criar automação, o Guia não recebia nem "Criar automação conversando" nem
# "Usar um Decisor na automação", e respondeu que precisava de integração (conta 16, 05/10/2026).
#
# A tela de cada fluxo vem do mapa gerado (`- rota:`) e as outras telas que ele atende, do campo
# `- cobre:` de porques.md. Conferência por igualdade de texto, nunca por padrão.
#
# O fluxo longo é semeado em pedaços, todos com a rota (#3570). Entra um pedaço por fluxo, o primeiro (o começo do
# fluxo, como antes), e o teto continua sendo de MAX fluxos: o resto do fluxo vem pela busca, se a pergunta for sobre ele.
module Autonomia::Guide::FluxosDaTela
  MAX = 4
  ROTA = '- rota: `'.freeze
  COBRE = '- cobre:'.freeze

  module_function

  def para(agent, rota)
    nome = rota.to_s.strip
    return [] if agent.nil? || nome.empty?

    # O banco separa as candidatas pelo nome da tela no texto (sem o embedding, que é pesado); a
    # conferência exata fica no Ruby — "automacoes_nova" não pode casar com "automacoes_nova_x".
    trecho = "%#{::ActiveRecord::Base.sanitize_sql_like(nome)}%"
    ::Autonomia::Agents::KnowledgeEntry.where(autonomia_agent_id: agent.id, status: :ready)
                                       .where('content LIKE ?', trecho)
                                       .select(:id, :content, :source_id, :chunk_index, :metadata, distancia)
                                       .order(:chunk_index)
                                       .select { |entrada| atende?(entrada.content, nome) }
                                       .uniq { |entrada| fluxo_de(entrada) }
                                       .first(MAX)
  end

  # O bloco `### ` do pedaço (`CorteDaBaseDoSistema`); trecho semeado antes do #3570 não tem: cada um é um fluxo.
  def fluxo_de(entrada)
    bloco = entrada.metadata.to_h['bloco']
    bloco.nil? ? [:trecho, entrada.id] : [entrada.source_id, bloco]
  end

  # A confiança da resposta lê `neighbor_distance` de cada trecho usado, e só a busca por vetor traz
  # essa coluna. O fluxo da tela é sinal forte (a pessoa está nela), como o achado por palavra do
  # Retriever: mesmo patamar. Sem a coluna, o Guia quebrava ao responder a partir do fixo.
  def distancia
    ::Arel.sql("#{::Autonomia::Agents::Config::RETRIEVAL_STRONG_MATCH.to_f} AS neighbor_distance")
  end

  def atende?(conteudo, rota)
    conteudo.to_s.each_line.any? do |linha|
      linha.start_with?("#{ROTA}#{rota}`") || cobre(linha).include?(rota)
    end
  end

  def cobre(linha)
    return [] unless linha.start_with?(COBRE)

    linha.delete_prefix(COBRE).split(',').map(&:strip)
  end
end
