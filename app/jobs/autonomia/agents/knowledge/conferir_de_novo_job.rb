# #3532 — a revisão terminou sem parecer porque a IA estava fora (`revisao_incompleta`): o sistema confere de novo sozinho,
# uma vez, na hora que a tela mostra (Source::NOVA_LEITURA_EM). Só confere se o material continua igual: sem outra leitura
# no meio-tempo (o token é o mesmo) e ainda sem parecer. Não relê o arquivo: o texto já está gravado.
class Autonomia::Agents::Knowledge::ConferirDeNovoJob < ApplicationJob
  queue_as :medium

  def perform(source_id, token)
    source = Autonomia::Agents::Source.for_kept_agents.find_by(id: source_id)
    return unless source&.sync_token == token && Autonomia::Agents::Material::Motivo.de(source) == 'revisao_incompleta'

    Autonomia::Agents::Knowledge::Reviewer.new(source: source, token: token).review_source!
    Autonomia::Agents::Knowledge::Reviewer.recompute_overall!(source.agent) if source.care_id.nil?
  end
end
