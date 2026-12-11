# #3543 — a nova tentativa, sozinha, das páginas do site que não abriram na leitura (Processors::Site). Primeiro pede só
# essas páginas, com a mesma educação: se nenhuma abre, marca que desistiu (a tela troca o relógio pelo cartão, com "Contar
# na conversa" e "Ler de novo") sem reler nada, sem custo e sem tirar o site da busca. Se alguma abre, o site é lido de
# novo inteiro, marcado como a nova tentativa: o que cair de novo fica com a pessoa.
# Só age se o material continua pronto daquela leitura: relido, apagado ou falho no meio-tempo, não faz nada. A marca e o
# começo da releitura vão na mesma trava da linha (como a nova leitura sozinha do IngestJob, #3532): um "Ler de novo" da
# pessoa no mesmo instante ou já trocou o token (esta não acontece) ou espera esta começar e a substitui.
class Autonomia::Agents::Knowledge::NovaTentativaDoSiteJob < ApplicationJob
  queue_as :low

  SITE = Autonomia::Agents::Knowledge::Processors::Site

  def perform(source_id, token)
    source = Autonomia::Agents::Source.for_kept_agents.find_by(id: source_id)
    return unless source&.ready? && source.sync_token == token

    enderecos = que_cairam(source)
    return if enderecos.empty?
    return source.anotar_site!(token, 'desistiu' => true, 'nova_tentativa_em' => nil) unless alguma_abre?(enderecos)

    reler(source, token)
  end

  private

  def reler(source, token)
    novo = source.with_lock { source.begin_ingestion! if source.anotar_site!(token, SITE::TENTATIVA_SOZINHA => true) }
    Autonomia::Agents::Knowledge::ProcessJob.perform_later(source.id, novo) if novo
  end

  def que_cairam(source)
    site = source.metadata.to_h[SITE::CHAVE].to_h
    return [] if site['desistiu']

    Array(site['caiu']).filter_map { |pagina| pagina['url'] }
  end

  def alguma_abre?(enderecos)
    busca = SITE::BUSCA.new
    enderecos.any? { |endereco| busca.pagina(endereco).tipo == :pagina }
  end
end
