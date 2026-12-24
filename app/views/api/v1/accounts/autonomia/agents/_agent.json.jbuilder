json.id agent.id
json.name agent.name
json.avatar_url agent.avatar_url
json.agent_type agent.agent_type
# V2.1 — onde o agente atua (external/internal/both) + se declarou ter base de conhecimento.
json.actuation agent.actuation
json.with_knowledge agent.with_knowledge != false
json.status agent.status
json.mode agent.mode
json.human_card agent.human_card
json.greeting agent.greeting
json.fallback_message agent.fallback_message
json.handoff_rule agent.handoff_rule
json.starter_questions agent.starter_questions
json.tone agent.tone
# ALLOWLIST do jsonb `config`: só as chaves que o FE consome (PanelTune/PanelKnowledge/PanelPublish
# leem handoff_strategy/knowledge_confidence; with_knowledge/knowledge_summary
# acompanham por contrato). Chaves INTERNAS (knowledge_refresh_token, builder_active_thread_id,
# system_key, guide_*, test_allowlist_phones, topic_map bruto...) NUNCA saem por aqui.
# `audience`/`response_window` (#284 · Entrega 2a): público-alvo e horário de atuação (PanelTune).
# `audience_unknown_contact`: o que fazer com conversa sem contato quando há público-alvo.
# `faq_suggestions` (#284 · 2b): toggle da geração de sugestões de FAQ (aba Conhecimento).
# `booking_agent_ids` (#1307): as pessoas da página liberadas para a IA, como gravadas (conferidas ao salvar; vazio =
# todas). Id que deixou de ser da página depois continua aqui até o próximo salvar; a IA confere de novo a cada turno.
# `booking_page_id` (#1196): a página de agendamento que liga a agenda da IA (PanelTune).
# `canal_pedido` (#2490): o canal que o dono pediu ao Construtor na criação (whatsapp, instagram… ou nenhum); a Confira
# de um rascunho reaberto sugere só a caixa desse canal.
# `ferramentas_sugeridas` e `ferramentas_tambem` (#2858 F3): as prontas escolhidas na criação; a Confira de um rascunho
# reaberto mostra "já vem com" e "também combina" a partir delas.
# `atendimento` (#1479): o endereço e o telefone do bloco "Endereço e telefone" da página do agente.
json.config agent.config.to_h.slice('handoff_strategy', 'handoff_target_id',
                                    'with_knowledge', 'knowledge_confidence', 'knowledge_summary',
                                    'audience', 'response_window', 'audience_unknown_contact',
                                    'faq_suggestions', 'booking_page_id', 'booking_agent_ids', 'canal_pedido',
                                    'ferramentas_sugeridas', 'ferramentas_tambem', 'atendimento')
# #3211 — o agente contratado do catálogo: o modelo, os dados da corretora e o estado do login na seguradora. Do acesso,
# só o `payload_publico` (a dica do login, nunca o login nem a senha). nil para quem não é contratado.
# #3273: a comissão (financeiro) vai no `acesso` só para quem administra a conta.
# #3505: `horario_equipe`, os 7 dias da equipe no formato do `working_hours` da caixa (ausente = ainda não escolhido), e
# `comportamento`, o jeito de atender (o padrão para o contratado de antes, que é o que a instrução dele lê).
# #3270: `plano`, o preço e o estado do modelo na conta (dias grátis, pausado ou liberado), para a faixa da página.
# #3505: `perguntas`, o que o agente pergunta para cotar (`Contratados::Perguntas`): { id, texto, bloco, fixa, tirada }.
marca = agent.marca_do_contratado
json.contratado(marca&.slice('modelo', 'nome_agente', 'nome_corretora', 'sobre_corretora', 'horario_equipe')
                     &.merge('comportamento' => marca['comportamento'].presence ||
                                                Autonomia::Agents::Contratados::Contratar::COMPORTAMENTO_PADRAO,
                             'acesso' => agent.acesso_da_seguradora&.payload_publico(administrador: Current.account_user&.administrator?),
                             'plano' => Autonomia::Agents::Contratados::Gratis.para_tela(agent.account, marca['modelo']),
                             'perguntas' => Autonomia::Agents::Contratados::Perguntas.para_tela(agent)))
# #3504 — a Lia: as escolhas da corretora (#3518: a apresentação e o horário da equipe também), para a página base. nil
# nos demais.
json.cotacao Autonomia::Insurance::QuoteAgent::Escolhas.para_a_tela(agent)
# Revisor v2: MAPA DE TEMAS + confiança geral + resumo da base (UI de Conhecimento). Seguros de
# expor (vêm do jsonb `config`, NUNCA de instruction/scaffold). Já estão dentro de `config`; expô-los
# no topo dá chaves estáveis ao FE.
json.topic_map Array(agent.topic_map)
json.knowledge_confidence agent.knowledge_confidence
json.knowledge_summary agent.knowledge_summary
json.enabled agent.enabled
# #647 — canais (inboxes) ligados ao agente, lido pelo cartão. Conta sobre os vínculos carregados (o preload da
# listagem, sem N+1). #1366: só os ativos — a área desmarcada fica arquivada (deleted_at) e não é canal.
json.channels_count(agent.agent_inboxes.count { |vinculo| vinculo.deleted_at.nil? })
# #1366 — a tela nunca mostra "Atendendo" para quem não tem onde trabalhar. O predicado é do servidor (Agent).
json.tem_onde_trabalhar agent.tem_onde_trabalhar?
# Tema 14 (#1434) — quem este agente ajuda, quando ele é ajudante (vazio nos demais). O "quando chamar" vem na rota /ajuda.
json.ajuda(agent.vinculos_de_ajudante.filter_map { |vinculo| { id: vinculo.agent.id, name: vinculo.agent.name } unless vinculo.agent.deleted? })
# Tema 14 (#1434), tela — nasceu como "Ajuda outros agentes" (a marca de origem). A tela distingue o ajudante do Copiloto
# mesmo antes do vínculo (rascunho continuado, ajustes avançados) e esconde o que não é dele (Testar como cliente).
json.ajudante agent.ajudante_de_origem?
# #3306 — só responde comentários: os posts e anúncios em que foi escolhido (os ids do cuidado; o post é lido na Meta pela
# tela). Lê os cuidados pré-carregados da lista (sem N+1).
json.so_comentarios agent.so_comentarios?
json.cuida(agent.so_comentarios? ? agent.cuidados_de_comentarios.sort_by(&:id).map { |care| { id: care.id, kind: care.target_kind } } : [])
# #1433 (tema 13) — agente da equipe: tem vínculo ativo de área e nenhum de porta. A tela mostra "Na equipe" em vez de
# "Atendendo" (ele recebe a conversa quando alguém passa; não atende primeiro). Lê os vínculos carregados (sem N+1).
vinculos_ativos = agent.agent_inboxes.select { |vinculo| vinculo.deleted_at.nil? }
json.na_equipe vinculos_ativos.any?(&:area?) && vinculos_ativos.none?(&:porta?)
# IP oculto: `scaffold` JAMAIS é exposto. `instruction` só aparece em modo manual (texto do
# próprio usuário, visível); em modo guiado a instrução é gerada pelo Construtor e permanece oculta.
json.instruction agent.instruction if agent.manual?
# #3 INSTRUÇÃO VIVA (C): booleano SEGURO (NUNCA o texto) para o FE saber se um agente guiado já tem
# instrução (foi finalizado). Usado pelo PanelTest para avisar que um rascunho não-finalizado ainda
# não reflete o comportamento real. IP OCULTO preservado: expõe presença, não conteúdo.
json.has_instruction agent.instruction.present?
# #3530 — a linha e a gaveta "Ligações" da página e, na lista, o "· atende ligações" do cartão: a regra, o canal que
# recebe ligação e se a conta tem a chave de IA dela. Sem as flags `agente_de_voz` e `ligacoes_no_painel`, não vem (e
# nada é lido). Com elas, a chave e a parada da conta vêm uma vez por resposta (a lista passa `ligacoes_da_conta`) e as
# caixas, dos vínculos já carregados.
conta_ligacoes = if local_assigns.key?(:ligacoes_da_conta)
                   local_assigns[:ligacoes_da_conta]
                 else
                   Autonomia::Agents::LigacoesNaTela.da_conta(agent.account)
                 end
ligacoes = Autonomia::Agents::LigacoesNaTela.para(agent, conta: conta_ligacoes) if conta_ligacoes
json.ligacoes ligacoes if ligacoes
# #4066 — a opção "Responder sobre o seguro do cliente": se está ligada e o que falta para funcionar (OpcaoDoSeguro.para).
# Não vem para quem não pode tê-la nem na conta sem a flag. A lista passa o que é da conta, lido uma vez.
seguros_da_conta = if local_assigns.key?(:seguros_da_conta)
                     local_assigns[:seguros_da_conta]
                   else
                     Autonomia::Agents::OpcaoDoSeguro.da_conta(agent.account)
                   end
seguro_do_cliente = Autonomia::Agents::OpcaoDoSeguro.para(agent, conta: seguros_da_conta) if seguros_da_conta
json.seguro_do_cliente seguro_do_cliente if seguro_do_cliente
# #3622 — a voz do agente: o gênero gravado, de onde veio ('nome' ou 'pessoa') e o aviso da troca de nome ({ tipo:
# 'trocou' | 'perguntar', voz }), que a página mostra no bloco "Nome e jeito de falar".
json.voz Autonomia::Agents::VozDoNome.para_tela(agent)
json.created_at agent.created_at
json.updated_at agent.updated_at
