# Pedidos que põem alguém para falar sozinho com o cliente, ou para gastar por consulta (#4085): o agente que passa a
# atender, a IA dos comentários, a saudação da caixa, a campanha que sai agora. O desfazer desliga de novo, mas não
# recolhe o que já foi dito. Só a passagem de desligado para ligado conta: ajustar o que já estava ligado tem desfazer.
class Autonomia::Guide::LigaQuemFala < Autonomia::Guide::RegraDoPedido
  REGRAS = {
    **ao_editar('conta', :conta_resolve_ou_traduz?),
    **ao_editar('inboxes/:id', :caixa_manda_sozinha?),
    **ao_editar('campaigns/:id', :campanha_sai?),
    **ao_editar('autonomia/agents/:id', :agente_passa_a_atender?),
    **ao_editar('autonomia/ferramentas_prontas/:id', :consulta_paga_ligada?),
    **ao_editar('captain/assistants/:id', :assistente_resolve?),
    'PUT autonomia/agents/:agent_id/onde_atende' => :agente_em_caixa_nova?,
    'POST autonomia/ferramentas_prontas/incluir' => :consulta_paga_incluida?,
    'POST autonomia/agents/:id/test' => :teste_com_escrita_fora?,
    'POST conversations/:conversation_id/passar_para' => :passa_para_a_ia?,
    'PUT crm/caixas/:inbox_id' => :agente_novo_na_caixa?,
    'PUT agentes_do_post/:id/estado' => :volta_a_cuidar?,
    'PUT seus_posts/cuidados' => :cuida_de_todos?,
    'PUT seus_posts/posts/:post_id/cuidado' => :cuida_do_post?,
    'PUT crm/meta_ads_connection/ads/:ad_id/cuidado' => :cuida_do_anuncio?,
    'POST seus_posts/posts/:post_id/cuidado/agente' => :agente_ja_ligado?,
    'POST crm/meta_ads_connection/ads/:ad_id/cuidado/agente' => :agente_ja_ligado?,
    'PUT relacionamentos/seguros/renovacoes' => :cotacao_sozinha?
  }.freeze
  LIGADO = ::Crm::MetaAdsCommentCare::STATUSES.first
  AGENTE_ATIVO = ['active', ::Autonomia::Agents::Agent.statuses['active'].to_s].freeze
  AGENTE_INTERNO = ['internal', ::Autonomia::Agents::Agent.actuations['internal'].to_s].freeze

  # Mudar o prazo com a resolução ligada também conta: as conversas que passam do prazo novo se resolvem na hora, com a
  # mensagem de encerramento.
  def conta_resolve_ou_traduz?
    prazo = valores['auto_resolve_after']
    (prazo.present? && prazo.to_i != account.auto_resolve_after.to_i) || liga?('auto_translate', account)
  end

  def caixa_manda_sozinha?
    caixa = account.inboxes.find_by(id: caminho[:id])
    return false if caixa.nil?

    liga?('greeting_enabled', caixa) || liga?('csat_survey_enabled', caixa) ||
      (liga?('working_hours_enabled', caixa) && valores.fetch('out_of_office_message', caixa.out_of_office_message).present?)
  end

  def campanha_sai?
    campanha = account.campaigns.find_by(display_id: caminho[:id])
    return false if campanha.nil?

    liga?('enabled', campanha) || (campanha.one_off? && campanha.active? && em_breve?(valores['scheduled_at']))
  end

  def agente_passa_a_atender?
    agente = agentes.find_by(id: caminho[:id])
    return false if agente.nil? || agente.atende_cliente? || agente.agent_inboxes.kept.none?

    ligado?(valores.fetch('enabled', agente.enabled)) && AGENTE_ATIVO.include?(valores.fetch('status', agente.status).to_s) &&
      AGENTE_INTERNO.exclude?(valores.fetch('actuation', agente.actuation).to_s)
  end

  def agente_em_caixa_nova?
    agente = agentes.find_by(id: caminho[:agent_id])
    pedidas = Array(valores['area_inbox_ids'])
    pedidas += [valores['primeiro_inbox_id']] unless ligado?(valores['manter_primeiro'])
    agente.present? && (pedidas.compact_blank.map(&:to_i) - agente.agent_inboxes.kept.pluck(:inbox_id)).any?
  end

  def agente_novo_na_caixa?
    pedidos = Array.wrap(valores['ai_agents']).filter_map { |item| item['id'].presence&.to_i if item.is_a?(Hash) }
    na_caixa = ::Autonomia::Agents::AgentInbox.kept.where(account_id: account.id, inbox_id: caminho[:inbox_id]).pluck(:autonomia_agent_id)
    (pedidos - na_caixa).any?
  end

  def passa_para_a_ia? = valores['tipo'].to_s == 'ia'

  # O teste chama de verdade a ferramenta HTTP do agente: a que só lê não muda nada do outro lado.
  def teste_com_escrita_fora?
    agente = agentes.find_by(id: caminho[:id])
    agente.present? && ::Autonomia::Agents::Tools::Bound.for_agent(agente).any? { |ferramenta| !ferramenta.native? && ferramenta.escreve? }
  end

  def consulta_paga_incluida? = paga?(valores['fonte'])

  def consulta_paga_ligada?
    pronta = ::Autonomia::Agents::Tool.where(account_id: account.id).find_by(id: caminho[:id])
    pronta.present? && liga_pronta?(pronta) && paga?(pronta.fonte_pronta)
  end

  def assistente_resolve?
    modo = valores['config'].is_a?(Hash) ? valores['config']['auto_resolve_mode'] : nil
    modo.present? && modo.to_s != 'disabled'
  end

  def volta_a_cuidar? = cuidar? && !cuidando?(id: caminho[:id])
  def cuida_de_todos? = cuidar?
  def cuida_do_post? = cuidar? && !cuidando?(target_kind: 'post', target_id: caminho[:post_id].to_s)
  def cuida_do_anuncio? = cuidar? && !cuidando?(target_kind: 'ad', target_id: caminho[:ad_id].to_s)
  def agente_ja_ligado? = ligado?(valores['ligar'])

  # Quem passa a cotar, ou a enviar a proposta, sem ninguém da equipe no meio: cada renovação nova escreve ao segurado.
  def cotacao_sozinha?
    config = ::Carteira::RenovacaoConfig.find_by(account_id: account.id)
    quem_cota = valores['quemCota'] || config&.quem_cota
    return false if quem_cota.blank? || quem_cota == ::Carteira::RenovacaoConfig::NINGUEM

    quem_cota != config&.quem_cota ||
      (valores['quemEnvia'] == ::Carteira::RenovacaoConfig::SOZINHO && config&.quem_envia != ::Carteira::RenovacaoConfig::SOZINHO)
  end

  private

  def agentes = ::Autonomia::Agents::Agent.where(account_id: account.id)
  def paga?(fonte) = ::Autonomia::FerramentasProntas::Catalogo.buscar(fonte)&.premium? == true
  def liga_pronta?(pronta) = ligado?(valores['ligada']) && !pronta.enabled?
  def cuidar? = valores['status'].to_s == LIGADO
  def cuidando?(alvo) = ::Crm::MetaAdsCommentCare.exists?(account_id: account.id, status: LIGADO, **alvo)
end
