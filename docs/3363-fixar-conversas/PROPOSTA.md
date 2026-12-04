# Fixar conversas no topo da lista (#3363)

Estado em 03/12/2026: telas aprovadas pelo Rodrigo e código pronto. Este documento descreve o que foi feito; onde a proposta mudou ao virar código, está escrito.

## Como a lista funciona hoje

**No servidor**

- `ConversationFinder#conversations` (`app/finders/conversation_finder.rb:210`) atende a lista comum: abas, status, caixa, time, etiqueta, funil e pastas do e-mail. `Conversations::FilterService#conversations` (`app/services/conversations/filter_service.rb:67`) atende o filtro avançado e a pasta salva.
- Os dois terminam em `Conversations::SortService.apply`, que desempata por `id`. É o único lugar da ordem.
- A página tem 25 conversas e usa deslocamento (`page`). O acesso, as abas e os filtros são aplicados antes da ordem.
- Os contadores saem antes da ordem e da página (linha 181).
- O `enterprise/` só acrescenta leituras de SLA em `conversations_base_query`. Três módulos do fork entram por cima de `set_up` ou `find_all_conversations` (pastas do e-mail, filtro do link, conversa do conector). Nenhum mexe em `conversations`.
- `conversations` não tem índice em `last_activity_at`. A lista de hoje já ordena todas as conversas que passaram no filtro.
- A busca da lista tem ordem própria e não passa pelo `SortService`.

**Na tela**

- O painel junta as páginas por `id`, sem repetir, e ordena de novo com `sortComparator` (`store/modules/conversations/helpers.js:289`).
- Ela é usada em três lugares: `getAllConversations`, `getFilteredConversations` e `sortByUnreadStatus`, no `ChatList.vue`.
- O aviso em tempo real vai para todos que veem a conversa. Por isso, o estado de uma pessoa não pode ir nele.

**O menu**

- O menu do card só abre com o botão direito do mouse, ou com toque longo no Android. No iPhone não abre. Os itens não recebem foco do teclado.
- Quem só lê conversas vê apenas "Abrir em nova aba" e "Copiar link".

## Como ficou

### Tabela

`conversas_fixadas`: `account_id`, `user_id`, `conversation_id`, `created_at`. Nada muda em `conversations`.

- Índice único em (`user_id`, `conversation_id`), que também impede duplicar com dois cliques. Índices em `conversation_id` e em (`account_id`, `user_id`).
- Chaves estrangeiras com exclusão em cascata para conta, pessoa e conversa. A migration cria tabela vazia, sem preencher nada.
- A tabela está em `Autonomia::ExclusaoDaConta`, que tem teste de guarda.
- Quem sai da conta, sem ser apagado, perde o que fixou nela (`AccountUser`, ao sair). Se voltar, começa sem nenhuma.
- Fixar não altera a linha da conversa. Assim, não dispara automação, webhook, prazo, distribuição nem aviso aos colegas.

### Rotas

- `GET /conversas_fixadas`: os números das conversas que a pessoa fixou e ainda pode ler.
- `POST` e `DELETE /conversations/:id/fixar`: exigem `ConversationPolicy#view?`, a regra de leitura. Repetir o pedido dá o mesmo resultado.

### Ordem no servidor

1. O painel pede a lista com `fixadas_primeiro=1`. Sem esse parâmetro, a resposta é a de hoje. Isso preserva o aplicativo oficial, as integrações por token e o MCP `list_conversations`, que promete "mais recentes primeiro".
2. O servidor lê os ids que a pessoa fixou naquela conta. Se não houver nenhum, a consulta da lista é idêntica à de hoje.
3. Se houver, o `SortService` põe um critério na frente: `(conversations.id IN (...)) DESC`, e depois a ordenação escolhida e o desempate por `id`.

A fixada antiga vem na primeira página porque a ordem é feita antes do corte das páginas. Ela só aparece se passar pelo acesso, pela aba e pelos filtros, que continuam antes da ordem.

### Ordem na tela

O módulo `conversasFixadas` da loja guarda os números fixados. O `ChatList.vue` põe as fixadas na frente num ponto só, o `conversationList`, depois de toda a ordenação e de todo filtro que já existiam. Dentro de cada grupo a ordem não muda. Quem não fixou nada recebe a mesma lista, sem passar por nada.

Mudou em relação à proposta: ela mexia no `sortComparator` e em três lugares da loja. Um ponto só, na lista, faz o mesmo e não toca a loja de conversas.

Duas listas não põem as fixadas na frente: o histórico de um contato, que segue a ordem do tempo, e a lista antiga (chave `lista_quem_espera` desligada), que não tem como desafixar.

O card passou a ter a conversa como chave (`ConversationList.vue`). Antes a chave era a posição: quando a lista mudava de ordem, o foco e o menu aberto ficavam na conversa que caísse naquele lugar.

O estado fica fora do objeto da conversa. Um aviso em tempo real, uma conversa que reabre ou um resultado de busca não apagam o alfinete.

### Rolagem sem repetir nem pular

- **Fixar uma que já está na lista** empurra as outras para baixo. A página seguinte repete uma conversa já carregada, e o painel junta por `id`.
- **Desafixar** puxa as outras para cima, e a página seguinte pularia conversa. O painel descarta o pedido que estiver a caminho e recomeça da página 1, sem esvaziar a tela.
- **Fixar em outra aba, ou pela busca, uma que esta lista ainda não tinha**: recomeça da página 1, que já a traz no topo.
- **Dois computadores abertos**: fixar ou desafixar avisa só a própria pessoa (`pubsub_token` dela). O aviso leva só o número da conta, e a tela relê o conjunto inteiro. Assim, dois avisos fora de ordem não deixam a tela errada. Ao voltar a conexão, o painel relê também.

Mudou em relação à proposta: ela pedia de novo só a última página. Isso não bastava ao desafixar mais de uma conversa seguida.

### Custo da consulta

- Uma leitura a mais por página da lista, pelo índice (`account_id`, `user_id`), de poucas linhas.
- Para quem fixou, uma comparação a mais por conversa numa ordenação que já é feita por inteiro. Na ordenação padrão (última atividade) não há índice de ordem a perder. Na ordenação por data de criação há (`account_id`, `status`, `created_at`): quem fixou deixa de parar cedo nele e ordena tudo, como já acontece nas outras ordenações. O EXPLAIN mede as duas.

Medido em produção em 03/12/2026 com o [EXPLAIN.sql](EXPLAIN.sql), só leitura, em cerca de 6.500 conversas abertas:

| Ordenação | Hoje | Com 5 fixadas | Com 200 fixadas |
|---|---|---|---|
| Última atividade (padrão) | 3,2 ms | 7,5 ms | 6,8 ms |
| Data de criação | 0,1 ms | 7,1 ms | não medido |

- É uma leitura só de cada consulta, com o banco aquecido (nada veio do disco). Serve para a ordem de grandeza: a diferença entre 5 e 200 fixadas está dentro da variação.
- Quem não fixou nada continua com o tempo de hoje. Na data de criação, quem fixou deixa de aproveitar o índice, como previsto.
- A medição cobre a ordenação. A leitura das fixadas da pessoa não foi medida, porque a tabela ainda não existe em produção.

### Arquivos do Chatwoot tocados

`conversation_finder.rb`, `filter_service.rb`, `sort_service.rb`, `routes.rb`, `api/inbox/conversation.js`, `ChatList.vue`, `ConversationItem.vue`, `SnackbarContainer.vue`, `actionCable.js`, `contextMenu/Index.vue`, `menuItem.vue`, `menuItemWithSubmenu.vue` e `ContextMenu.vue`. No fork: `CardDaConversa.vue`. O resto está em arquivo próprio.

O alfinete, os três pontinhos e o item do menu existem só na lista nova (chave `lista_quem_espera`, ligada em todas as contas). Não há chave própria.

### Testes

- Servidor: `spec/finders/conversation_finder_fixadas_spec.rb` (SQL igual para quem não fixou ou não pediu, todas as ordenações, páginas, contadores, abas, acesso, pessoas e contas), `spec/requests/api/v1/accounts/conversas_fixadas_spec.rb` (rotas e aviso em tempo real) e `spec/enterprise/requests/conversas_fixadas_permission_spec.rb` (quem só lê).
- Tela: `fixar/specs/rolagemComFixadas.spec.js` (a lista e a loja reais contra um servidor de mentira com 80 conversas), `fixar/specs/menuDaConversa.spec.js` (menu, teclado e toque) e os testes dos componentes tocados.
- Falta: abrir e fechar o menu num iPhone e num Android de verdade, depois do deploy.

## Decisões de produto

O Rodrigo aceitou a recomendação em todas, em 03/12/2026.

1. **Os três pontinhos ficam sempre à vista no celular, em todas as conversas?** Recomendo sim. Sem eles, quem usa iPhone não consegue fixar. É a única mudança que aparece para quem não fixou nada. No computador eles só aparecem com o mouse em cima. Alternativa: só toque longo, que fica escondido.
2. **Entre as fixadas, qual fica primeiro?** Recomendo a ordenação escolhida na lista, como na proposta inicial: a fixada com mensagem nova sobe entre as fixadas.
3. **Existe limite de fixadas?** Recomendo nenhum. A consulta não exige.
4. **Conversa resolvida continua fixada?** Recomendo sim: sai da lista de abertas como hoje, aparece no topo em "Resolvidas" e volta fixada se reabrir.
5. **A busca põe fixadas primeiro?** Recomendo não. O resultado segue a ordem da busca, e o alfinete aparece.
6. **Quem só lê conversas também fixa?** Recomendo sim, porque fixar só muda a lista da própria pessoa.
7. **Se o contato abrir uma conversa nova, o alfinete passa para ela?** No WhatsApp, o alfinete é da pessoa; aqui, é da conversa. Recomendo não passar nesta entrega e decidir depois do uso. A caixa que abre conversa nova a cada atendimento vai sentir essa diferença.

## Diretor de arte

Primeira rodada: 7,0, com quatro achados altos, todos corrigidos no desenho. Final: **8,5**, sem crítico nem alto.

O que ele deixou para o código, e entrou neste PR (menos o aparelho real):

- No toque, abrir "Prioridade" não pode fazer o menu pular para cima. Fixar a posição ao abrir e rolar por dentro. Abrir uma opção fecha a outra.
- "Prioridade", "Atribuir etiqueta" e "Atribuir Agente" abrem pelo teclado (Enter ou seta para a direita), e a barra de espaço aciona o item. Já não abriam antes.
- Quem só lê conversas também vê "Fixar conversa", com teste.
- O aviso na tela precisa de `role="status"`, para o leitor de tela anunciar que fixou.
- Teste em iPhone real: abrir pelos pontinhos, fixar e tocar fora para fechar.

Nas telas do produto (03/12/2026): **8,8**, sem crítico nem alto. Os textos encurtados passaram, no claro e no escuro. Dois achados médios e dois baixos, do toque, foram corrigidos: as opções abrem sempre à vista, tocar fora não chega à conversa de baixo, o item aberto mantém 44 px e a seta gira.

Já existia e fica fora desta entrega: topo do filtro avançado só com ícones, "None" em inglês na lista de agentes, "Excluir conversa" sem destaque e sem o nome da pessoa.

## Prints

Em `prints/`, com nome `número-cena-largura-tema.png`: os componentes do produto, com a loja real, rotas simuladas e dados inventados.
