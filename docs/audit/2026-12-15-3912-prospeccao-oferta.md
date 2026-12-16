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
- CI do PR 2: a trava da Central de Ajuda pediu um artigo para a tela da oferta. Entrou o 16.20 ("Testar a Prospecção grátis e decidir se continua"), no `de8611e8bd`.

## PR 3: faixa, OK, pausa das buscas novas e cobrança (15/12)

- Servidor: `Prospecting::PlanoController` (show, aceitar, parar, historico; mudar e o histórico só o administrador). A cobrança sem agente é `Cobranca.da_prospeccao`, com os textos próprios em `autonomia.planos_de_agente.prospeccao` por cima dos comuns.
- Pausa (decisão 3): `Prospecting::Config.pausa` diz `gratis` ou `parou`. `SearchesController#create` recusa com 402 `prospecting.buscas_pausadas` e uma frase por motivo. A automação para com `prospeccao_pausada`, depois dos motivos de busca paga interrompida. Listas, leads, funil e exportação continuam.
- Super admin: parar a Prospecção usa a mesma cobrança, e a conta sem plano é recusada.
- Tela: `PlanoDaProspeccao` fica no alto da porta, de Suas buscas e da tela antiga. Quem já paga vê a linha discreta no fim da página. Na tela de conferir, a faixa só aparece depois de uma busca recusada.
- A busca recusada abre a janela do OK com "Sua busca não foi feita", e o OK faz a busca na hora. Quem não administra recebe um aviso curto, e a faixa ganha destaque.
- Central: o artigo 16.20 ganhou o caso da busca recusada.

### PR 3: revisões (15/12)

- /code-review high: 6 achados, todos corrigidos. Os dois mais sérios eram a tela de conferir sem a faixa (o OK não abria) e o super admin conseguir parar a Prospecção numa conta sem plano.
- Codex, 11 achados. Corrigidos 9:
  - corrida entre leituras do plano e na troca de conta;
  - a tela de conferir;
  - o OK que agora refaz a busca;
  - a lista da tela antiga que sumia na recusa;
  - a ordem dos motivos da automação;
  - o `admin` preguiçoso no spec;
  - as linhas do `formatos-das-acoes.json`;
  - o idioma sem texto próprio, que cai no inglês;
  - os specs de busca permitida, que agora exigem 201.
- Os 2 que ficaram de fora, os dois com o mesmo desenho da Cotação:
  - quem só tem `prospecting_view` recebe 401 ao aceitar, porque a checagem do módulo vem antes;
  - uma corrida de 500 no aviso do super admin, se outro super admin liberar a conta entre a gravação e a releitura.
- Diretor de arte: a rodada 1 deu 6. Entraram:
  - a linha da busca na janela e a busca refeita depois do OK;
  - o título "Parar a cobrança no fim dos dias grátis?";
  - o aviso curto para quem não administra;
  - o OK de contorno longe do fim;
  - a linha de quem paga no fim da página;
  - os textos que dizem que as listas ficam.
- Diretor de arte, rodada 2: 5 dos 12 estados abaixo de 9. Entraram:
  - a frase da busca logo abaixo do título da janela;
  - a busca guardada é esquecida quando a janela fecha sem o OK, e também para quem não administra;
  - o "Continuar" de contorno com a cobrança parada até o último dia;
  - o botão de parar alinhado ao texto em 390;
  - os prints refeitos, com a tela de conferir.
- Diretor de arte, rodada 3: 9 em todos os estados. Fica uma nota: a data de hoje no aparelho pode diferir do fuso da conta no último dia, e só muda o botão de cheio para contorno.

### PR 3: revisão sobre a main com o PR 2 (15/12)

- As linhas do PR são as mesmas 1.475 do head revisado (`f7acd88031`); a main só trouxe o que estava em volta.
- /code-review high: 1 achado, corrigido. O Guia respondia "Quero testar grátis" a quem pedia para continuar ou parar a cobrança; o texto agora cobre os três, como o da Cotação.
- Codex, rodada 1 (cortada pelo limite de tempo, sem a lista final): simulou duas corridas na troca de conta sem recarregar a página. O trocador de conta do painel recarrega, então elas pedem uma volta de vários passos no histórico do navegador.
  - A janela aberta numa conta confirmava a cobrança em outra com o mesmo texto. Corrigido no servidor: a versão da janela leva a conta, e a outra recebe 409.
  - A busca recusada que responde depois da troca pode ser refeita na conta nova. Fica registrada, sem conserto: não mistura dados nem cobrança.
- O relatório da cobrança do mês lê todos os aceites, e a Prospecção entra sem mudança.
- Codex, rodada 2, só leitura: nada de permissão, de conta `legado` nem na versão da janela. Quatro achados fora deste PR:
  - três casos de borda do relatório da cobrança do mês, anteriores ao #3912 e comuns à Cotação: Issue #3942;
  - sugerir e escolher a cidade continua chamando o Google na pausa. Fica assim: a decisão 3 pausa só a busca nova, e a pessoa precisa do lugar escolhido para o OK refazer a busca.

## PR 4 — destaque no menu e aviso no sino (#3926)

- O que entrou:
  - o "Destaque no menu" aceita a Prospecção e mostra os dias grátis também no cartão compacto;
  - a notificação `prospeccao_plano` (19), só no painel;
  - o `Autonomia::Prospecting::AvisoDoPlano`, herdado do da Cotação, com um job de hora em hora;
  - o OK tira do sino os avisos do plano;
  - o formulário do Super Admin passa a salvar o agente e o título.
- Validação local:
  - rubocop sem ofensas;
  - eslint sem erro;
  - i18n, Guia e Central em dia;
  - vitest um por vez: pilulaDaCotacao 6, ForkSidebarNav 27, avisoDoPlano 3, InboxCard 10, planoDoContratado 54 e PlanoDaProspeccao 15.
- /code-review high: 2 achados leves.
  - O `<select>` do Administrate ficou, porque o Super Admin é interno.
  - A mudança do negrito no aviso da Cotação foi registrada no PR.
- Diretor de arte:
  - na rodada 1, 8 (o aviso cortado em 390, o preço não dito, o aviso que ficava depois do OK e o compacto sem o "grátis");
  - na rodada 2, 9 em todos os estados do PR;
  - entrou o texto da faixa da pausa, do PR 3.
- Codex: 11 achados.
  - Consertados:
    - o seletor do Super Admin, que salvava o par como texto;
    - o título escondido no destaque;
    - o aviso que ficava depois do OK;
    - o spec da marcação como lido.
  - Ficaram para acompanhamento, todos já existiam na Cotação:
    - as setas da caixa de entrada nos avisos da conta;
    - a entrega a vários administradores;
    - o idioma do evento em tempo real;
    - o diagnóstico de push;
    - o custo da passada;
    - os specs de isolamento e do formulário.
- CI do PR 3: 1 spec falhou, a parada nos dias grátis, porque estava no bloco da pausa e sem o OK. Consertado no `f7acd88031` e trazido ao PR 4.
- 15/12, com a main do Chatwoot 4.20.3: o teste da marca no Redis lia no relógio real uma marca de 3 dias gravada em 08/12 e falhou na CI em 15/12. Agora lê no dia da passada.
