# As etapas do funil que o Guia monta e corrige (#4087). Nenhum cliente sai do lugar: etapa com cliente ou automação nunca é
# apagada nem muda de sentido, e a caixa sempre tem uma etapa de entrada.
#
#   EtapasDoFunil.new(funil:, corrigindo: false).gravar(etapas)   # montar, ou montar de novo para outra empresa
#   EtapasDoFunil.new(funil:, corrigindo: true).gravar(etapas)    # o que a pessoa pediu, com os ids de `Atual`
class Onboarding::Montagem::EtapasDoFunil
  def initialize(funil:, corrigindo:)
    @funil = funil
    @corrigindo = corrigindo
  end

  # A etapa que muda de nome continua sendo a mesma, com os clientes dela.
  def gravar(novas)
    antigas = @funil.stages.order(:position, :id).to_a
    de_antes = antigas.dup
    novas = com_as_em_uso(novas, antigas) if @corrigindo
    novas.each_with_index do |nova, ordem|
      mesma = antigas.delete(mesma_etapa(antigas, nova)) || @funil.stages.new(account: @funil.account)
      gravar_etapa(mesma, nova, ordem, novas.size - 1, era_o_fim: mesma == de_antes.last)
    end
    sobras(antigas, de_antes)
  end

  private

  def sobras(antigas, de_antes)
    ficam, saem = antigas.partition { |etapa| em_uso?(etapa) }
    entrar_pela_primeira(@corrigindo ? saem : de_antes, fora: antigas)
    saem.each(&:destroy!)
    antes_do_fim(ficam) if ficam.any?
  end

  # Etapa só sai vazia. Na correção, a que tem cliente ou automação continua no lugar dela, mesmo que o pedido a tire.
  def com_as_em_uso(novas, antigas)
    ids = novas.pluck('id')
    # Da última para a primeira: cada uma acha no lugar a que vinha depois dela.
    antigas.each_with_index.reverse_each.with_object(novas.dup) do |(etapa, ordem), lista|
      next if ids.include?(etapa.id) || !em_uso?(etapa)

      lugar = lugar_entre(lista.pluck('id'), antes: antigas.first(ordem).map(&:id), depois: antigas.drop(ordem + 1).map(&:id))
      lista.insert(lugar, Onboarding::Montagem::Atual.etapa_de(etapa))
    end
  end

  # O lugar que troca menos etapas de ordem com ela; no empate, o mais adiante. Sempre antes do novo fim: a etapa que o pedido
  # tirou só é o fim se já era, e aí fica depois das que vinham antes dela.
  def lugar_entre(ids, antes:, depois:)
    if depois.empty?
      anterior = ids.rindex { |id| antes.include?(id) }
      return anterior + 1 if anterior
    end

    ids.each_index.min_by { |lugar| [(ids.first(lugar) & depois).size + (ids.drop(lugar) & antes).size, -lugar] }
  end

  # Quem chega pela caixa entra na primeira: na correção, só se a etapa de entrada saiu; para outra empresa, sempre.
  def entrar_pela_primeira(etapas, fora:)
    primeira = @funil.stages.where.not(id: fora).order(:position, :id).first
    [Crm::PipelineInbox, Crm::InboxSetting, Crm::AgentBookingProfile].each do |quem|
      # Só troca o ponteiro, como o `Crm::PipelineStages::Destroyer`.
      quem.where(account: @funil.account, default_stage: etapas).update_all(default_stage_id: primeira.id) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  # Montando para outra empresa, as etapas com cliente ficam logo antes do fim.
  def antes_do_fim(ficam)
    *comeco, fim = @funil.stages.where.not(id: ficam).order(:position, :id).to_a
    [*comeco, *ficam, fim].each_with_index { |etapa, ordem| etapa.update!(position: ordem) }
  end

  # A chance de fechar que a pessoa ajustou fica. A do fim é sempre 100, e quem deixou de ser o fim perde a dela.
  def gravar_etapa(etapa, nova, ordem, ultima, era_o_fim:)
    etapa.win_probability = 100 * ordem / ultima if etapa.new_record? || era_o_fim || ordem == ultima
    etapa.update!(name: nova['nome'], position: ordem, metadata: etapa.metadata.to_h.merge('ai_criteria' => nova['quando']))
  end

  # Na correção, pelo id que veio de `Atual`. Montando para outra empresa, aproveita as vazias que o Guia já tinha feito: o
  # cliente que está em "Orçamento" não vira "Fechou".
  def mesma_etapa(antigas, nova)
    @corrigindo ? antigas.find { |etapa| etapa.id == nova['id'] } : antigas.find { |etapa| !em_uso?(etapa) }
  end

  def em_uso?(etapa)
    etapa.cards.exists? || etapa.stage_automations.exists?
  end
end
