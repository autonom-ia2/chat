# `null` quando ainda não existe — é assim que a tela sabe se oferece criar ou abrir.
if @agent
  json.payload do
    json.id @agent.id
    json.name @agent.name
    json.agent_type @agent.agent_type
    json.enabled @agent.enabled
    # #1525 — nasce parado e sem canal: a aba convida a escolher onde ele atende. Mesmo predicado da lista (`_agent`).
    json.status @agent.status
    json.tem_onde_trabalhar @agent.tem_onde_trabalhar?
    # A1 (#3709) — os canais em que ele atende, com o nome, para a aba Cotação dizer onde o agente atende a quem só tem
    # `insurance_view` (a lista de caixas do agente pede `autonomia_view`). O mesmo recorte de `tem_onde_trabalhar?`.
    vinculos = @agent.agent_inboxes.kept.where(account_id: @agent.account_id, papel: Autonomia::Agents::AgentInbox::PAPEIS)
    json.channels(vinculos.includes(:inbox).order(:id).filter_map do |vinculo|
      { id: vinculo.inbox.id, name: vinculo.inbox.name, channel_type: vinculo.inbox.channel_type } if vinculo.inbox
    end)
    # Os ramos que este agente sabe cotar. Um agente sem especialista responderia sobre seguro e não
    # cotaria — a tela precisa poder mostrar isso. Só os que atendem nesta conta: residencial existe em todo
    # agente, mas só cota onde a conexão tem o ramo (`Builder.disponivel?`).
    disponiveis = @agent.specialists.enabled.order(:id).select { |s| Autonomia::Insurance::QuoteAgent::Builder.disponivel?(s) }
    # #3703 — `ramo` é o produto do Aggilizador que o especialista cota (`auto`, `residencial`...): a aba Conexão marca
    # por ele quais produtos da corretora o agente cota. Nulo em especialista que a Autonom.ia não mantém.
    json.specialists(disponiveis.map do |s|
      { slug: s.slug, name: s.name, ramo: Autonomia::Insurance::QuoteAgent::Builder.ramo_do_especialista(s) }
    end)
    # #3518 — as escolhas da corretora que a tela mostra e altera (o mesmo recorte da página do agente).
    json.cotacao Autonomia::Insurance::QuoteAgent::Escolhas.para_a_tela(@agent)
  end
else
  json.payload nil
end
