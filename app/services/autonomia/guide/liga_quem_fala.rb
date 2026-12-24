# Pedidos que soltam muita coisa de uma vez, gastam por consulta ou mandam algo que não se recolhe (#4085): a campanha
# que sai agora, a consulta paga, a cotação e o lembrete da renovação que vão sozinhos ao segurado, as conversas que se
# fecham em massa.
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
    'PUT relacionamentos/seguros/renovacoes' => :fala_sozinha_com_o_segurado?
  }.freeze
  AJUSTES_DA_RESOLUCAO = %w[auto_resolve_after auto_resolve_ignore_waiting].freeze

  # O prazo novo da resolução automática fecha, na próxima passada do job, as conversas que já passaram dele, com a
  # mensagem de encerramento. Sem nenhuma vencida, o ajuste só vale daqui para a frente. As que o prazo de hoje já
  # fecharia não contam: não é este pedido que as fecha. A conta é lida de novo: um ajuste anterior do mesmo turno já pode
  # ter ligado o prazo.
  def fecha_conversas_agora?
    return false unless valores.keys.intersect?(AJUSTES_DA_RESOLUCAO)

    hoje = ::Account.find(account.id).settings.to_h.slice(*AJUSTES_DA_RESOLUCAO)
    vencidas(hoje.merge(valores.slice(*AJUSTES_DA_RESOLUCAO))).where.not(id: vencidas(hoje).select(:id)).exists?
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

  # A tela "Ajustar renovações" salva os dois na mesma ação: a cotação e o lembrete.
  def fala_sozinha_com_o_segurado?
    config = ::Carteira::RenovacaoConfig.find_by(account_id: account.id)
    lembrete_ligado?(config) || cotacao_sozinha?(config)
  end

  private

  # #4143: o lembrete que estava desligado passa a escrever aos clientes. Ligar o que já está ligado não muda nada.
  def lembrete_ligado?(config) = ligado?(valores['avisarCliente']) && config&.aviso_ligado_em.nil?

  # Quem passa a cotar, ou a enviar a proposta, sem ninguém da equipe no meio: cada renovação nova escreve ao segurado.
  def cotacao_sozinha?(config)
    quem_cota = valores['quemCota'] || config&.quem_cota
    return false if quem_cota.blank? || quem_cota == ::Carteira::RenovacaoConfig::NINGUEM

    quem_cota != config&.quem_cota ||
      (valores['quemEnvia'] == ::Carteira::RenovacaoConfig::SOZINHO && config&.quem_envia != ::Carteira::RenovacaoConfig::SOZINHO)
  end

  # As mesmas de `Conversations::ResolutionJob`, com estes ajustes: o prazo, e se as que esperam a equipe ficam.
  def vencidas(ajustes)
    prazo, poupa = ajustes.values_at(*AJUSTES_DA_RESOLUCAO)
    prazo = numero(prazo)
    conversas = account.conversations.where.not(contact_id: nil)
    ligado?(poupa) ? conversas.resolvable_not_waiting(prazo) : conversas.resolvable_all(prazo)
  end

  # Fora do site, a campanha sai uma vez, na hora marcada; sem hora, `Campaign` grava a de agora.
  def envio_unico_agora?(campanha)
    caixa = valores.key?('inbox_id') ? account.inboxes.find_by(id: numero(valores['inbox_id'])) : campanha.inbox
    quando = valores.fetch('scheduled_at', campanha.scheduled_at)
    caixa.present? && !caixa.web_widget? && (horario(quando).nil? || em_breve?(quando))
  end

  def paga?(fonte) = ::Autonomia::FerramentasProntas::Catalogo.buscar(fonte)&.premium? == true
end
