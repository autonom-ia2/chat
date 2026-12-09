# #2881: o modelo pronto de ramo desta conversa (nil sem modelo: conta sem o pacote `seguros`, flag desligada, a Lia, e
# também depois que o agente começou a atender, quando as listas já não mudam por aqui).
modelo_pronto = Autonomia::Agents::ModelosDeRamo::Rascunho.para_a_criacao(@thread)
json.payload do
  json.id @thread.id
  json.agent_id @thread.autonomia_agent_id
  json.status @thread.status
  json.messages @thread.messages
  # IP oculto: o `state.draft_config` pode conter instruction/scaffold gerados pelo Construtor —
  # NUNCA expor. Só liberamos os campos de progresso da conversa, explicitamente filtrados.
  json.state do
    json.needs_more_info @thread.state['needs_more_info']
    json.next_question @thread.state['next_question']
    json.turn @thread.state['turn']
    # GAP (A) — o FE usa para o gate "não tenho material" (decisão do usuário de avançar a etapa de
    # materiais sem subir nada). Lido do jsonb `state`; campo seguro (não é IP).
    json.no_materials_declared ActiveModel::Type::Boolean.new.cast(@thread.state['no_materials_declared']) || false
    # FALHA NUNCA SILENCIOSA: sem isto o front só sabia "failed" e mandava o dono reenviar a mensagem —
    # orientação errada numa falha determinística (o mesmo texto falharia de novo). `error` é o código do
    # erro, `error_fields`/`truncated_fields` são NOMES DE COLUNA e `applied` diz se algo foi gravado no
    # agente. Todos seguros; o `draft_config` (IP oculto) segue fora daqui.
    json.error @thread.state['error']
    json.error_fields Array(@thread.state['error_fields'])
    json.truncated_fields Array(@thread.state['truncated_fields'])
    json.applied @thread.state['applied']
    # #2490: o canal que o dono pediu na conversa (whatsapp, instagram… ou nenhum). Leitura do Construtor, não é IP.
    json.canal_pedido @thread.state['canal_pedido'] if @thread.state.key?('canal_pedido')
    # #3547: o nome que o dono deu na conversa, para a tela não mostrar o provisório "Novo agente" até o fechamento.
    # Só o nome sai do `draft_config`; o resto dele (instrução, cartão, saudação…) continua fora.
    nome_do_rascunho = @thread.state.dig('draft_config', 'name').to_s.strip
    json.nome nome_do_rascunho if nome_do_rascunho.present?
    # #2858 F3: as ferramentas prontas do agente novo ("já vem com" e "também combina", chaves do catálogo). Não é IP.
    # #2881: com modelo pronto, as duas saem da marca do modelo (o que o dono tirou ou incluiu vale na hora).
    if modelo_pronto
      json.merge! modelo_pronto.chaves_das_prontas
    else
      json.ferramentas_sugeridas Array(@thread.state['ferramentas_sugeridas']) if @thread.state.key?('ferramentas_sugeridas')
      json.ferramentas_tambem Array(@thread.state['ferramentas_tambem']) if @thread.state.key?('ferramentas_tambem')
    end
    # #1428 (piloto): o ajuste aplicou parte e ainda falta algo ou pergunta. Só existe onde o piloto rodou.
    json.parcial @thread.state['parcial'] if @thread.state.key?('parcial')
    # #1428 (entrega C, piloto): as respostas prontas da pergunta aberta (do Construtor, ou os botões fixos do conflito).
    # Só com o piloto ligado: desligado no meio da conversa (o rollback), as do último turno do piloto não aparecem.
    if @thread.state.key?('opcoes_de_resposta') && Autonomia::Agents::Fase2.ligada?(@thread.account)
      json.opcoes_de_resposta Array(@thread.state['opcoes_de_resposta'])
    end
    # #1428 (parte 3, piloto): o último ajuste pedido por pedido e se ainda dá para desfazer. Só textos que o Construtor
    # escreveu para o dono (`pedido`, `resumo`); nunca o campo, a conferência, a instrução ou o andaime.
    json.resultado Autonomia::Agents::ResultadoDoAjuste.new(@thread).to_h if Autonomia::Agents::ResultadoDoAjuste.mostrar?(@thread)
  end
  # #2881: o que a tela mostra do modelo pronto (listas com o que o dono mudou, ferramentas liberadas com a frase "Use
  # quando", cartões pagos sugeridos e perguntas de teste). Nulo sem modelo. O roteiro é dado nosso e não sai daqui.
  json.modelo_pronto modelo_pronto&.para_tela
  json.created_at @thread.created_at
  json.updated_at @thread.updated_at
end
