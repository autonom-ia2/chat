# Canais de cada funil (#1140, correção 1): quem receberia as conversas de cada assunto da caixa se a tela salvasse agora.
# A regra é a do motor de entrega (Crm::Entrega::QuemCuida.na_caixa), com as linhas de acesso que o Gravador gravaria
# (Crm::Caixas::Gravador#acessos_previstos). Nada é gravado.
#
#   { triagem: [user_id, ...], funis: { pipeline_id => [user_id, ...] }, sem_passagem: ['triagem', pipeline_id, ...] }
#
# `triagem`: conversa ainda sem card. `funis`: um por funil que a tela marcou, na ordem dela. `sem_passagem` (#4255): onde o
# agente de IA da plataforma não chama a equipe. Com ele atendendo, a conversa fica com ele, e a tela não promete ninguém: a
# conversa sem card (Crm::Ai::AvaliacaoDepoisDaFala) e o funil em que nenhuma etapa passa. Robô de outro sistema passa a
# conversa por conta própria.
class Crm::Caixas::QuemRecebe
  def initialize(account:, inbox:, dados:)
    @account = account
    @inbox = inbox
    @dados = dados
  end

  def perform
    acessos = acessos_depois_de_salvar
    {
      triagem: ids(nil, acessos),
      funis: funis.to_h { |funil| [funil.id, ids(funil.id, acessos)] },
      sem_passagem: sem_passagem
    }
  end

  private

  # As linhas que restringem, como o motor lê (Crm::Entrega::QuemCuida#acessos_por_pessoa), com as da tela por cima.
  # Quem a tela não mandou fica como está no banco; quem vai cuidar de tudo (nil) sai.
  def acessos_depois_de_salvar
    gravadas = Crm::InboxAgentAccess.where(account_id: @account.id, inbox_id: @inbox.id).includes(:agent_pipelines).select(&:restricts?)
    previstas = Crm::Caixas::Gravador.new(account: @account, inbox: @inbox, user: nil, dados: @dados).acessos_previstos
    gravadas.index_by(&:user_id).merge(previstas).compact
  end

  def ids(pipeline_id, acessos)
    Crm::Entrega::QuemCuida.na_caixa(inbox: @inbox, pipeline_id: pipeline_id, acessos: acessos).map(&:id)
  end

  # Só funis ativos da conta: os outros o Gravador recusaria.
  def funis
    @funis ||= begin
      marcados = Array(@dados[:pipeline_ids]).map(&:to_i).uniq
      @account.crm_pipelines.active.where(id: marcados).includes(:stages).sort_by { |funil| marcados.index(funil.id) }
    end
  end

  def sem_passagem
    return [] unless Autonomia::Agents::AgenteSoInforma.ligada?(@account)

    ['triagem', *funis.reject { |funil| passa?(funil) }.map(&:id)]
  end

  def passa?(funil) = funil.stages.any? { |etapa| Crm::Entrega::PassagemDaCaixa.ligada?(funil, etapa) }
end
