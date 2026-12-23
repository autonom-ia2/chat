# Pedidos que soltam muita coisa de uma vez, gastam por consulta ou mandam algo que não se recolhe (#4085): a campanha
# que sai agora, a consulta paga, a cotação que vai sozinha ao segurado, as conversas que se fecham em massa.
#
# Ajuste que a pessoa pediu e que dá para desligar NÃO entra aqui: a saudação da caixa, a tradução, o agente que passa a
# atender, a IA dos comentários. O Guia faz na hora, conta o que já está valendo, e o Desfazer desliga.
class Autonomia::Guide::LigaQuemFala < Autonomia::Guide::RegraDoPedido
  REGRAS = {
    **ao_editar('conta', :fecha_conversas_agora?),
    **ao_editar('campaigns/:id', :campanha_sai?),
    **ao_editar('autonomia/ferramentas_prontas/:id', :consulta_paga_ligada?),
    'POST autonomia/ferramentas_prontas/incluir' => :consulta_paga_incluida?,
    'POST autonomia/agents/:id/test' => :teste_com_escrita_fora?,
    'PUT relacionamentos/seguros/renovacoes' => :cotacao_sozinha?
  }.freeze

  # O prazo novo da resolução automática fecha, na próxima passada do job, as conversas que já passaram dele, com a
  # mensagem de encerramento. Sem nenhuma vencida, o ajuste só vale daqui para a frente. As que o prazo de hoje já
  # fecharia não contam: não é este pedido que as fecha.
  def fecha_conversas_agora?
    return false unless valores.keys.intersect?(%w[auto_resolve_after auto_resolve_ignore_waiting])

    prazo = numero(valores.fetch('auto_resolve_after', account.auto_resolve_after))
    poupa = ligado?(valores.fetch('auto_resolve_ignore_waiting', account.auto_resolve_ignore_waiting))
    ja_fecharia = vencidas(account.auto_resolve_after, ligado?(account.auto_resolve_ignore_waiting))
    vencidas(prazo, poupa).where.not(id: ja_fecharia.select(:id)).exists?
  end

  def campanha_sai?
    campanha = account.campaigns.find_by(display_id: caminho[:id])
    return false if campanha.nil?

    liga?('enabled', campanha) || (campanha.active? && valores.keys.intersect?(%w[scheduled_at inbox_id]) && envio_unico_agora?(campanha))
  end

  # O teste chama de verdade a ferramenta HTTP do agente: a que só lê não muda nada do outro lado.
  def teste_com_escrita_fora?
    agente = ::Autonomia::Agents::Agent.where(account_id: account.id).find_by(id: caminho[:id])
    agente.present? && ::Autonomia::Agents::Tools::Bound.for_agent(agente).any? { |ferramenta| !ferramenta.native? && ferramenta.escreve? }
  end

  def consulta_paga_incluida? = paga?(valores['fonte'])

  def consulta_paga_ligada?
    pronta = ::Autonomia::Agents::Tool.where(account_id: account.id).find_by(id: caminho[:id])
    pronta.present? && ligado?(valores['ligada']) && !pronta.enabled? && paga?(pronta.fonte_pronta)
  end

  # Quem passa a cotar, ou a enviar a proposta, sem ninguém da equipe no meio: cada renovação nova escreve ao segurado.
  def cotacao_sozinha?
    config = ::Carteira::RenovacaoConfig.find_by(account_id: account.id)
    quem_cota = valores['quemCota'] || config&.quem_cota
    return false if quem_cota.blank? || quem_cota == ::Carteira::RenovacaoConfig::NINGUEM

    quem_cota != config&.quem_cota ||
      (valores['quemEnvia'] == ::Carteira::RenovacaoConfig::SOZINHO && config&.quem_envia != ::Carteira::RenovacaoConfig::SOZINHO)
  end

  private

  # As mesmas de `Conversations::ResolutionJob`; `poupa`: as que esperam resposta da equipe ficam.
  def vencidas(prazo, poupa)
    conversas = account.conversations.where.not(contact_id: nil)
    poupa ? conversas.resolvable_not_waiting(prazo) : conversas.resolvable_all(prazo)
  end

  # Fora do site, a campanha sai uma vez, na hora marcada; sem hora, `Campaign` grava a de agora.
  def envio_unico_agora?(campanha)
    caixa = valores.key?('inbox_id') ? account.inboxes.find_by(id: numero(valores['inbox_id'])) : campanha.inbox
    quando = valores.fetch('scheduled_at', campanha.scheduled_at)
    caixa.present? && !caixa.web_widget? && (horario(quando).nil? || em_breve?(quando))
  end

  def paga?(fonte) = ::Autonomia::FerramentasProntas::Catalogo.buscar(fonte)&.premium? == true
end
