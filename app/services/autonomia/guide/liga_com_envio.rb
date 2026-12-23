# #3106 (revisão do Codex) — ligar uma automação que já está gravada com ação que sai da plataforma (mandar mensagem,
# e-mail, webhook; o retorno que manda mensagem sozinho) faz ela agir sozinha dali em diante, e o desfazer não recolhe
# o que ela mandou. O nó `x-sem-volta` do esquema só via o corpo do pedido; com `{active: true}` sem as ações, as
# gravadas passavam sem confirmação. Aqui elas são conferidas pelo mesmo esquema, como se viessem no corpo.
#
# Só a passagem de desligada para ligada conta: renomear uma automação que já estava ligada segue com desfazer. #4085:
# na regra ligada, mudar quando ou para quem ela age (evento, condições, espera) também confirma: ela passa a mandar a
# outras pessoas. Desligá-la no mesmo pedido não confirma: parada, ela não manda a ninguém.
module Autonomia::Guide::LigaComEnvio
  REGRAS = ['PATCH automation_rules/:id', 'PUT automation_rules/:id'].freeze
  QUANDO_E_PARA_QUEM = %w[event_name conditions execution_delay].freeze
  ETAPAS = ['PATCH crm/stage_automations/:id', 'PUT crm/stage_automations/:id'].freeze

  module_function

  # `dados` com o corpo já como a plataforma vai recebê-lo (`PeloQueFaz.sem_volta?` normaliza antes).
  def liga?(account, acao, dados)
    return false unless dados && (REGRAS + ETAPAS).include?(acao)

    regra = REGRAS.include?(acao)
    ligar, lista = regra ? %w[active actions] : %w[enabled steps]
    corpo = ::Autonomia::Guide::Formatos::Conferencia.new(acao, dados[:corpo], conta: account).valores
    id = (dados[:caminho] || {}).to_h.with_indifferent_access[:id]
    gravada = gravada(account, regra, id) if liga_sem_a_lista?(corpo, ligar, lista)
    gravada ||= da_regra_ligada(account, id) if regra && muda_o_alcance?(corpo, ligar, lista)
    gravada.present? && ::Autonomia::Guide::Formatos::Conferencia.new(acao, { lista => gravada }, conta: account).sem_volta?
  end

  # O pedido liga e não traz as ações (as que vierem, o esquema já confere no corpo).
  def liga_sem_a_lista?(corpo, ligar, lista)
    ActiveModel::Type::Boolean.new.cast(corpo[ligar]) == true && corpo[lista].blank?
  end

  def muda_o_alcance?(corpo, ligar, lista)
    return false if ActiveModel::Type::Boolean.new.cast(corpo[ligar]) == false

    corpo.keys.intersect?(QUANDO_E_PARA_QUEM) && corpo[lista].blank?
  end

  def da_regra_ligada(account, id) = account.automation_rules.find_by(id: id, active: true)&.actions

  # As ações da automação desligada; nil quando ela não existe ou já estava ligada.
  def gravada(account, regra, id)
    if regra
      automacao = account.automation_rules.find_by(id: id)
      automacao.actions unless automacao.nil? || automacao.active?
    else
      automacao = account.crm_stage_automations.find_by(id: id)
      automacao.steps.map { |passo| passo.attributes.slice('action_type', 'action_config') } unless automacao.nil? || automacao.enabled?
    end
  end
end
