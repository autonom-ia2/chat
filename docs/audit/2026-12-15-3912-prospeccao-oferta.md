# #3912 — a oferta da Prospecção (15/12/2026)

A Prospecção ganha a oferta da Cotação (#3719): 7 dias grátis e, para continuar, o OK em R$ 47,00 por mês. Mesma
base: `Autonomia::PlanoDeAgente`, `PrecosDosAgentes`, `Contratados::Gratis`, `PlanosDeAgente::Cobranca`. Nenhum segundo
sistema de plano ou cobrança.

## Decisões do Rodrigo (15/12, na Issue)

1. Flag de oferta por conta, só administrador. Começa nas contas de teste 16 e 18.
2. Quem já tem a Prospecção ligada fica liberado sem cobrança (plano `legado`).
3. Sem OK no fim dos 7 dias, só as buscas novas pausam. Listas, empresas achadas, envio ao funil e exportação continuam.
4. Sem limite novo de buscas.
5. R$ 47,00 por mês (4.700 centavos), 7 dias, BRL, oferta desligada na instalação.

## Decisões de implementação

- **PR 1.** A chave do plano é `prospeccao`. Sem agente, o começo dos dias é o do plano (`gratis_desde`, ou a criação
  dele no plano liberado das contas atuais); sem plano, os dias não contam. A marca do super admin
  (`autonomia_prospecting_enabled`) passa a ser também a liberação sem cobrança, como a da Cotação; o plano acompanha
  por `Prospecting::Liberacao` (botão da conta e aba "Agentes cobrados").
  - Ligar a marca não cria plano (a marca basta). Tirar a marca de uma conta sem plano, ou só com o plano `legado` sem
    aceite, apaga esse plano e tira a Prospecção da conta, como antes do #3912 (achado do /code-review: senão o
    "Disable" do super admin deixaria a conta em pausa em vez de tirar a página). Com um plano começado (oferta ou
    "Começar plano"), só a liberação sai e a conta segue o plano.
  - As contas atuais: a tarefa `autonomia:planos_de_agente:contas_atuais` grava o plano `legado` liberado. Em produção,
    o SQL do runbook `docs/runbooks/cobranca-dos-agentes.md` (prévia só leitura e gravação em `BEGIN` sem `COMMIT`),
    pela Orquestração, com o OK do Rodrigo.

## Validação

- rubocop nos arquivos tocados: sem ofensas. rspec só na CI.
- `node scripts/check-fork-i18n.mjs` e `node scripts/guide-map/check.mjs`: em dia.

## PR 1: revisão do Codex (15/12)

Cinco achados no commit `f907c456af`, todos tratados antes do primeiro push:

1. Alto. O super admin começava um plano, mas a Prospecção só abria pela marca: a conta ficava sem a página nos dias grátis. `Prospecting::Config.enabled?` passa a ser a marca ou o plano (inclusive em pausa: no PR 3 só as buscas novas param).
2. Médio. O SQL do runbook não travava as contas: trava agora numa CTE com `FOR UPDATE`, como a tarefa; e só roda depois do deploy do PR 1.
3. Médio. O spec do formulário de preços esperava três agentes nos erros: entrou a linha da Prospecção.
4. Baixo. O selo "Ainda não começou" na conta liberada só pela marca: já corrigido no `50c395e937`.
5. Baixo. Começar o plano com o preço da instalação em 0 prometia pausa: a janela diz agora que nada é cobrado e as buscas nunca pausam.

## PR 1: queda na fila de merge (15/12)

- O PR caiu duas vezes na fila, no `inbox_spec` (contagem de auditorias: 3 em vez de 1). Não era código da Prospecção.
- Causa: `spec/builders/messages/instagram/message_builder_spec.rb`, que chegou com o Chatwoot 4.20.3, roda sem a transação de
  teste e apagava as caixas, mas não as 2 auditorias delas. Os testes novos deste PR mudaram a divisão das partes da CI, e ele passou a
  rodar antes do `inbox_spec`.
- Conserto: o teste do Instagram apaga as auditorias que criou, e o `inbox_spec` conta só as da própria caixa na criação.
- Validação: rubocop sem ofensas. rspec só na CI.

## PR 2: a oferta (15/12)

- Flag `prospeccao_oferta`, posição 19 da `feature_flags_ext_3` (1 << 18 = 262144), nasce desligada. Ligar só depois do PR 3 (a pausa), conta a conta, com o OK do Rodrigo.
- `Prospecting::Config.oferta?`: flag da conta, interruptor da oferta em Preços dos agentes, sem marca e sem plano. O payload da conta ganha `autonomia_prospecting_oferta`.
- `Prospecting::OfertaController` (show e comecar), só o administrador; começar grava o plano com origem `oferta` e os dias contando de agora. `POST .../oferta/comecar` só na tela (Guia), `GET .../oferta` fora do Guia.
- Tela: o item Prospecção do menu leva à oferta (só quem administra); um link da Prospecção leva à oferta; a oferta, com a Prospecção já aberta, leva ao começo dela.
- Fora deste PR: a lista de contas do perfil de nota (super admin) continua só com as contas da marca. Mexer no controller dele traria seis ofensas antigas do rubocop para a CI: Issue #3916.

Validação local do PR 2: rubocop sem ofensas nos arquivos tocados; `check-fork-i18n` ok; Guia em dia (330 fluxos, 0 sem explicação); eslint sem erro; vitest um por vez nos specs tocados (oferta 5, rotas 44, menu 8, achar 5, forkSidebarMenu 14, ForkSidebarNav 26, OfertaDaCotacao 4, prospecting.routes 2). O vitest desta worktree precisa de uma config temporária (fora do repositório) que aponta o `fake-indexeddb/auto` para o `node_modules` da própria worktree: o vite resolvia o arquivo no checkout principal e recusava.

### PR 2: main com o PR 1 e o #3925 (15/12)

- A posição 18 ficou com a `conectar_site_novo` (#3910); a `prospeccao_oferta` foi para a 19. Nenhum código de produto do PR mudou.
- Guia regerado e em dia; `check-fork-i18n` ok; eslint sem erro; rubocop sem ofensas; vitest dos specs tocados ok. Os formatos das ações só rodam com o Rails: conferidos pela CI (`formatos_spec`). rspec só na CI.

### PR 2: revisões (15/12)

- /code-review high: 2 achados leves. Os nomes das rotas agora vêm de `ROTAS` (corrigido). A lista do perfil de nota foi para a Issue #3916.
- Codex, 8 achados. Corrigidos 7:
  - a oferta não aparece com o plano já gravado (GET 404; a tela relê a conta e abre);
  - quem não administra recebe 403 com quem decide, não 401 (saiu a checagem do módulo);
  - sem resposta ao começar, a tela relê a conta antes de dizer que nada mudou;
  - preço em zero não fala em pagar;
  - começar leva o preço e os dias mostrados, e se mudaram responde 409 `oferta_mudou` sem gravar;
  - a resposta tardia não leva de volta quem saiu;
  - o Guia só leva à oferta com a flag.
- O achado que ficou de fora: `contaDaRota` lê a conta anterior na navegação interna entre contas. É anterior ao #3912 e foi para a Issue #3917.
- Diretor de arte, quatro rodadas: 7 → 8,5 → 9 nos estados com print → os caminhos do 409, do preço zero e do 404. Os textos saíram de "cards" e "própria tela", e "nada é cobrado" passou a aparecer antes do toque. O sucesso diz que os dias começaram. "Fale com a gente" é a ação principal na segunda falha, e o foco vai para o botão novo. Os prints estão fora do repositório, na pasta de notas da coordenação.
