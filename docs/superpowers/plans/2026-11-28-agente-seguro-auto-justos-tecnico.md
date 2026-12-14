# Plano técnico — Agente contratado Seguro Auto Justos (anual) — épico autonom-ia2/chat#3273

- **Autoridade de produto:** `docs/superpowers/plans/2026-11-28-agente-seguro-auto-justos.html` (versão 8, aprovada em 28/11).
  Em conflito, vale o HTML; este documento diz **como** construir.
- **Receita:** `~/.claude/skills/agente-contratado/SKILL.md` + `references/arquitetura.md` (B0–B4) + `references/licoes.md`.
- **Fatos da API (provados em produção):** `.superpowers/sdd/justos/chamadas-testadas.md`; fixtures anonimizadas em
  `.superpowers/sdd/justos/fixtures/`; mapa da doc em `.superpowers/sdd/justos/api-v2-mapa.md`.
- **Ledger:** `.superpowers/sdd/justos/progress.md` (rulings do coordenador; este plano acrescenta R-J1…R-J14 na seção 7).
- **Worktree:** `/Users/rodrigosilva/dev/worktrees/chat2you/3273-seguro-auto-justos`. PR1 na branch
  `feat/3273-nucleo-contratados` (da main); PR2 na branch `feat/3273-seguro-auto-justos` sobre o PR1 (ledger).
- Caminhos curtos usados abaixo: `SVC` = `app/services/autonomia/agents/`, `NAT` = `SVC/tools/native/`,
  `TELA` = `app/javascript/dashboard/routes/dashboard/autonomia/agentes/`, `JUS` = `app/services/autonomia/seguradoras/justos/`.

---

## 0. Pre-flight (tabela e rulings)

Varredura só leitura de 28/11 contra o código da main (`133367fd65`), o plano de produto v8, o ledger, a receita e as
fixtures. **51 conflitos achados.** Cada um virou um ruling R-P abaixo, e o texto das tarefas já está emendado: o que
está escrito nas tarefas vale; esta seção explica por quê.

### 0.1 Tabela

Pares de tarefas que dividem arquivo ou interface:

| Tarefas | Arquivo / interface | Achado | Ruling |
|---|---|---|---|
| T1 × T3 × T5 | `SVC/contratados.rb` | três escritores do mesmo arquivo; nenhum conflito de conteúdo | R-P1 (sequência) |
| T1 × T5 × T17 | `Base::VERSOES` × `seguro_auto_justos/base/` | a pasta `base/` já tem o rascunho da base **não rastreado** nesta worktree (branch do PR1); um `git add` de pasta o levaria ao PR1 ou ao T5 | R-P4 |
| T2 × T5 × T6 × T7 | `Seguradoras::Fornecedores` | T7/T8 leem a faixa da comissão, mas o T2 não cria leitor de `comissao` | R-P10 |
| T2 × T7 × T8 | `acesso_da_seguradora.rb` + controller | `resource ... only: [..., :update]` cria PATCH **e** PUT; o Guia lista os dois (`tools/:id` aparece nos dois verbos em `formatos-das-acoes.json`) e o `SO_NA_TELA_DO_GUIA` do plano só tapava o PATCH | R-P15 |
| T4 × T18 | `constants/contratados.js`, navegação | a rota do Justos não tem `:modelo`; navegar com `params: { modelo }` para ela descarta o parâmetro com aviso do vue-router | R-P30 |
| T5 × T6 | `JUS/codigos.rb` | T6 usa os códigos que o T5 cria; em paralelo, o T6 não carregaria | R-P1 |
| T6 × T9 | `Cliente#precificar` × `Precos.de` | o T6 dizia "devolve `Precos.de(resposta)` (T9)" e, na mesma linha, "devolve o Hash cru"; o T9 vem depois | R-P11 |
| T6 × T7 × T9 | forma de `opcoes` | a API devolve `coverages_available[peril] = { name, slug, description, mandatory, peril_options[] }`; o contrato do model presume `{ peril => [opção] }` sem dizer quem achata | R-P12 |
| T6 × T12 × T13 × T14 | construção do `Justos::Cliente` | nenhuma tarefa diz como o acesso (colunas `login`/`senha`) vira `broker_id`/`cnpj`; a `Conferencia` não tem `account_id` e precisa de login sem cache | R-P13 |
| T7 × T15 | `CotacaoDeAuto` | o T15 ("depois do T5") consulta a tabela do T7 | R-P27 |
| T10 × T12 × T13 × T14 | varredura de recusas | o id da saída é `basename#metodo#ordem` e o `recusa_guarda_spec` exige id único: `seguro_auto/falhas.rb#recusado#1` colide com `seguro_viagem/falhas.rb#recusado#1`; também colidem `pedido.rb`, `planos.rb`, `rotulos.rb` e `veiculo.rb` (este com a Lia) | R-P8 |
| T11 × T15 | `operate/responder.rb` (1.079 linhas, no `.rubocop_todo.yml`) | dois escritores; a Constraint 12 ("≤ ~200 linhas") seria lida como defeito no arquivo existente | R-P1, R-P33 |
| T11 × T12 × T13 × T14 | `Gravacao.gravar!` com a rede fora de transação | `with_lock` em registro sujo levanta (lição D4-31); rede dentro de lock prende a linha; o T14 grava ANTES do próprio lock (T11 correção 1) | R-P20 |
| T12 × T13 × T14 | `tools/registry.rb`, `recusa_registro_spec.rb` | três escritores; ordem já prevista | R-P1 |
| T12 × T13 × T16 | rodadas do turno | contratado sem prontas e sem ajudante cai em `QuoteAgent::Builder.rodadas_do_turno` = **1 rodada** e **sem** `UmaEscritaPorTurno` (só nas rodadas das prontas): a premissa do R-J4 é falsa e a renovação (recusa `seguradora_anterior` com a lista, depois a escolha) precisaria de uma 2ª chamada no mesmo turno | R-P21 |
| T8 × T18 | códigos de recusa na tela | `comissao_fora_da_faixa` e `acesso_pendente` (novos no 422) não têm texto em `utils/contratado.js` | R-P31 |
| T5 × T10 × T18 | catálogos i18n | `pnpm i18n:fork:check` roda a trava de cobertura (`checarCobertura`): texto pt com "ganh"/"perd" ("perda total", "ganha pontos") reprova sem decisão em `scripts/i18n-pacotes/fora-do-pacote.json` | R-P32 |

Uma linha por tarefa:

| Tarefa | Achado (conferido no código) | Ruling |
|---|---|---|
| Global | C16 "só o coordenador commita" × ledger; seção 5 com ondas em paralelo × "um committer por vez"; C8 não previa o PDF da Justos (traz o nome) no armazenamento; C9 "RecordInvalid sobe" × `Falhas` que nunca levanta; C10 cita `rastrear`, que **não existe** como helper (é convenção: método local que não se chama `registrar`); C12 × arquivos grandes existentes | R-P1, R-P18, R-P9, R-P33 |
| T1 | `module Autonomia::Agents::Contratados::Base` é compacto: `MODELOS` sem prefixo não resolve dentro dele; `allow(Base).to receive(:versao).with('modelo_teste')` quebra as outras chamadas de `versao` sem `and_call_original`; os specs da Bia chamam `chave_das_parciais(x.id)` (`base_em_dia_job_spec.rb:102,109`, `semear_base_job_spec.rb:100`), fora da lista mecânica | R-P6 |
| T2 | `conferir_acesso_spec.rb` cria o agente como `agent_type: 'custom'` **sem marca**: `Contratados.marca(agent)['modelo']` daria `NoMethodError`; "specs passam sem edição" era impossível | R-P7 |
| T3 | o comentário de `registry.rb:70` cita `Tools::Native::SeguroViagem::PortaDoContratado`; os 6 `include` usam a forma curta `SeguroViagem::PortaDoContratado` | emenda no T3 |
| T4 | a navegação para a página do modelo está em `components/CriarEmPassos.vue:176` (`router.push({ name: 'autonomia_contratado_modelo', ... })`), fora da lista de arquivos | R-P30 |
| T5 | `enabled:` da flag não dito (padrão: nasce ligada, como as linhas 1530-1534); leitor `Fornecedores.comissao` ausente; rodadas | R-P10, R-P21 |
| T6 | **dado pessoal real nas fixtures**: `cotacao_v2.json` e `put_coverages_annual.json` trazem em `user.name`/`user.surname` o nome real de uma pessoa (repo PÚBLICO); `precificar` contraditório; forma de `opcoes`; fábrica do cliente | R-P5, R-P11, R-P12, R-P13 |
| T7 | colunas jsonb sem `null`/`default` (o model e os specs presumem `{}`/`[]`) | R-P14 |
| T8 | não-administrador recebe **401** (`somente_administrador` levanta `Pundit::NotAuthorizedError`; o spec atual espera `:unauthorized`), não "403/404"; `autonomia.contratados.recusa.{acesso_pendente,comissao_fora_da_faixa}` não existem (o `render_recusa_do_contratado` lê `recusa.<motivo>`); `cnpj` já está no filtro de log (linha 37), falta só `broker_id` | R-P15 |
| T9 | qual franquia é majorada/básica/reduzida não estava escrito (a fixture: `franquia-10` dedutível 22.826, `franquia-7.5` 13.194, `franquia-5` 7.596); `amount` vem com 3 casas (`345.408`) | R-P16 |
| T10 | `pessoa` 404 → `NAO_ENCONTRADO`, e o `Falhas` mandava "confirme placa/chassi" para um CPF; `Falta` usada por T10 e T12 sem dono; `NotaNaHora` **já** está em `PONTOS` (`sem_texto_fixo_ao_cliente_spec.rb:79`); colisão de nomes | R-P17, R-P8 |
| T11 | `postada(token)` não existe; a chave de `PONTOS` é o método que chama o `MessageBuilder`; `fluxo_assincrono_sem_texto_pronto_spec` compara o texto literal `[blob.signed_id]` e tem `contain_exactly` da lista de arquivos; ledger: zero mudança fora do Justos | R-P3, R-P19 |
| T12 | rodadas; futuros em thread sem executor (autoload em thread com o pai esperando = deadlock no dev/test sem eager load); idempotência devolvia "já enviado" para cotação cujo PUT falhou; exemplos 3, 4, 6 e 9 do HTML sem caminho no código | R-P21 … R-P26 |
| T13 | premissa do `escreve? = false` (R-P21); lock (R-P20) | R-P20, R-P21 |
| T14 | `JSON_COM_ESPACO` está em `gerar_proposta_seguro_viagem.rb:71` (não 68) e `Enderecos.do_dono` em `interacao/enderecos.rb:27-31`; lock | emenda no T14, R-P20 |
| T15 | dependência do T7 | R-P27 |
| T16 | o spec "todo snake_case terminado em `_seguro_auto`" pede regex (regra de 20/09: métodos de string); aprovação | R-P28, R-P2 |
| T17 | o rascunho da base **já existe** (`base/*.md` não rastreados + `.superpowers/sdd/justos/base-report.md`); as fontes oficiais estão em `.superpowers/sdd/justos/oficial/` (o scratchpad citado some no reboot); o ledger tirou o "Pix só para 1 carro" e os números do Reclame Aqui, que a seção 8 do HTML ainda cita; o "artigo de 13/03/2026" não está nos 155 artigos (é comunicado publicado pela Revista Apólice) | R-P29, R-P2 |
| T18 | `meta.featureFlag` e `comFlags` usam `FEATURE_FLAGS.<NOME>` e a rota da Universal tem `ensureAutonomiaEnabled`; `conferirAcesso(agentId, { login, senha })` é usado pelo form da Bia; códigos novos; i18n; aprovação | R-P31, R-P32, R-P2 |
| T19 | sem conflito novo (gerados pelo artefato da CI, como já escrito) | — |
| Produto | o HTML (seção 10) lista 3 ferramentas; o plano tem 4 (R-J4) | R-P34 |

### 0.2 Rulings

| # | O quê | Porquê | Custo se errado |
|---|---|---|---|
| R-P1 | O implementador da tarefa commita; as tarefas rodam **em sequência**, um committer por vez, na ordem da seção 5 (que deixa de ter ondas paralelas). | Ledger (28/11): o índice git é um só na worktree. | Nenhum: o índice nunca tem dois escritores. |
| R-P2 | Os pontos de aprovação do Rodrigo (texto da instrução T16, telas T18, OK de gasto da base T17) vão **juntos no pedido de merge**. T16, T17 e T18 não esperam aprovação para implementar; as telas seguem o desenho já aprovado da Bia e passam pelo diretor de arte com prints reais. | Ledger: ele pediu para voltar só com CI verde. | Retrabalho de texto ou tela antes do merge. |
| R-P3 | T11 não muda nada para agente que não é o contratado Justos: o Responder e o `ChunkedDeliveryJob` só chamam `CartoesAntesDaFala` quando `CartoesDoTurno.antes(delivery)` (ou as referências do pedaço 0) não está vazio; cartão sem `posicao` segue idêntico; spec prova Bia e agente comum iguais. | Ledger. | Regressão de entrega em todos os agentes. |
| R-P4 | Commit só com caminhos explícitos (`git add <arquivo>`), nunca `git add -A`, `.` ou pasta. `seguro_auto_justos/base/*.md` só entra no commit do T17; o T5 commita só o `.keep`. | O rascunho da base está não rastreado na worktree desde o PR1. | Base no PR1 (re-semeadura paga sem OK) ou PR com arquivo de outra tarefa. |
| R-P5 | T6 copia as fixtures **anonimizando**: em `cotacao_v2.json` e `put_coverages_annual.json`, `user.name`/`user.surname` viram `JOANA`/`EXEMPLO` e `user.gender` vira `F` (igual a `pessoa_cpf.json`). Antes de copiar, varrer as 8 fixtures por nome, CPF, e-mail, telefone, placa e chassi; o relatório lista o que trocou. | Repo PÚBLICO; nome real de uma pessoa nas fixtures. | Dado pessoal publicado. |
| R-P6 | T1: dentro de `Base` usar `Autonomia::Agents::Contratados::MODELOS` por extenso; no spec, `allow(Base).to receive(:versao).and_call_original` antes do `.with('modelo_teste')`; `chave_das_parciais` também recebe o agente, e `chave_das_parciais(x.id)` → `chave_das_parciais(x)` entra no ajuste mecânico. Dentro de `semear!`, o kwarg `pasta` sombreia o método: chamar `self.pasta(...)`. | Módulo compacto não abre o escopo léxico de `Contratados`. | `NameError` ao carregar `Base` (toda a semeadura para). |
| R-P7 | T2: ajuste mecânico listado em `conferir_acesso_spec.rb`: o `let(:contratado)` passa a `agent_type: 'sdr'` com `config: { 'contratado' => <marca da Universal> }` (como `base_spec.rb:5-11`). Nada mais muda no spec. Sem fallback para "universal" no código. | Em produção só contratado chega ao `ConferirAcesso` (o controller dá 404 antes); fallback fixo seria gambiarra (regra 1). | Um spec da Bia editado (mecânico, listado). |
| R-P8 | Arquivos novos em `app/services/autonomia/agents` e `app/jobs/autonomia/agents` com basename único nessas pastas: `seguro_auto/falhas_do_auto.rb` (`FalhasDoAuto`), `pedido_do_auto.rb` (`PedidoDoAuto`), `planos_do_auto.rb` (`PlanosDoAuto`), `veiculo_do_auto.rb` (`VeiculoDoAuto`), `rotulos_do_auto.rb` (`RotulosDoAuto`). Nenhum método chamado `registrar`, `recusar`, `para_modelo`, `recusa`, `conferencia` ou `error` sem receptor (ou com `self`/`Recusa`) que não seja recusa de verdade (`VarreduraDeRecusas::REGISTRADORES`). | `recusa_guarda_spec` exige id `basename#metodo#ordem` único. | CI vermelha na guarda e gatilhos trocados entre Bia e Justos. |
| R-P9 | "Rastrear" = método privado local (nome livre, nunca `registrar`) que chama `Autonomia::Agents::Operate::TelemetriaDoTurno.registrar(...)` com receptor por extenso ou `Rails.logger.info/warn` com tag `[autonomia][seguro_auto]` e só ids, classe e código. Não existe helper `rastrear` compartilhado. | C10 citava helper inexistente. | Implementador inventa helper ou usa `registrar` e cai na varredura (D4-29). |
| R-P10 | T5 acrescenta `Fornecedores.comissao(fornecedor)` (`CATALOGO.fetch(f)[:comissao]`, nil na Universal); T7/T8 leem por ele. A flag nasce `enabled: true` (padrão das linhas 1530-1534). | Leitor não existia; flag nova nasce ligada (regra 07/11). | Comissão lida por caminho solto; flag desligada em conta nova. |
| R-P11 | `Cliente#precificar` devolve só o fatiado de `annual`: `{ 'total', 'installments' => [{ 'months', 'amount', 'total_amount' }] }`. Quem chama (T12, T13) aplica `Precos.de` (T9). O cliente não conhece `Precos`. | Ordem T6 → T9 e cliente só transporte. | Cliente acoplado a peça que ainda não existe. |
| R-P12 | `Cliente#cotar` já devolve `opcoes` achatadas: `{ peril => [{ 'slug', 'coverage_amount', 'deductible' }] }` lidas de `peril_options`, mais `plans` (`name`, `coverages_selected`), `quote_id`, `expiration_date`. É essa forma que o T7 grava e o T9 lê. | Forma real da API ≠ contrato. | T9 e T12 lendo formas diferentes. |
| R-P13 | T6 cria `Justos::Cliente.do_acesso(acesso)` (lê as colunas pelo mapa de `Fornecedores.campos('justos')`); `account_id:` é opcional e, sem ele, não há cache do Bearer; `entrar(cache: true)`; a `Conferencia` usa `Cliente.new(account_id: nil, ...).entrar(cache: false)`. | Ninguém montava o cliente a partir do acesso. | Cada ferramenta lendo coluna cifrada do seu jeito. |
| R-P14 | Migração do T7: jsonb `veiculo`, `condicoes`, `opcoes`, `gravado`, `pdf` com `null: false, default: {}`; `planos` com `null: false, default: []`; `proposta` nula. | O model e os specs presumem hash/array vazio. | `NoMethodError` em `nil`. |
| R-P15 | T8: rota explícita `patch 'acesso_da_seguradora', to: 'agents/acesso_da_seguradora#update'` (o `resource` segue `only: [:show, :create]`: nenhum PUT nasce) e `SO_NA_TELA_DO_GUIA` ganha só o PATCH; não-administrador → **401**; i18n novo `autonomia.contratados.recusa.{acesso_pendente,comissao_fora_da_faixa}` (en + pt_BR), recusa por `Contratar::Recusado`; filtro de log ganha só `broker_id` (o `cnpj` já está), e o `SentryHttpAuthScrubber` ganha `broker_id` e `cnpj`. | Código atual (rotas, spec do acesso, concern). | Escrita da comissão alcançável pelo Guia; spec com status errado. |
| R-P16 | T9: `COLISAO = { 'perda_total' => 'collision-total-loss', 'majorada' => 'franquia-10', 'basica' => 'franquia-7.5', 'reduzida' => 'franquia-5' }` além da ordem de cobertura; todo valor de dinheiro arredondado a centavos com `BigDecimal(valor.to_s).round(2)` antes de formatar. | `chamadas-testadas.md` e a fixture. | Franquia trocada; parcela "345,408". |
| R-P17 | T10: `Segurado.montar` trata `NAO_ENCONTRADO` como "nada achado" e devolve `Falta('dados_do_segurado', faltando: %w[nome data_nascimento sexo])`; `VeiculoDoAuto.resolver` converte `NAO_ENCONTRADO` em `Falta('veiculo_nao_encontrado')`; `FalhasDoAuto` não tem ramo `nao_encontrado`. `Falta` mora em `NAT/seguro_auto/falta.rb` (Struct `codigo, texto, faltando, extra`), criada no T10. | Exemplo 8 do HTML; peça usada por T10 e T12. | CPF não achado vira "confirme a placa". |
| R-P18 | C8: o PDF da Justos (traz o nome achado pelo CPF) é documento do próprio cliente, como o comparativo e o voucher da Bia: vai como anexo da mensagem; o blob sem mensagem é varrido em 30 min (T11). C9: só o `marcar_recusado` do `FalhasDoAuto` (marcação de melhor esforço dentro de uma falha) resgata `ActiveRecord::ActiveRecordError`, que inclui `RecordInvalid`, com log da classe; o resto segue a C9. | HTML seção 5a; a Bia faz igual (com `StandardError`, que aqui fica proibido). | Revisor reprovando o que o produto aceitou. |
| R-P19 | T11: `CartoesAntesDaFala.postada?(conversation, token)` é novo: mensagem da conversa com o token no atributo `autonomia_cartao_token`, procurada com `content_attributes::text LIKE` (peneira) e confirmada pelo atributo em Ruby, nunca `->>` (em produção a coluna é JSON dentro de texto; T11 correção 1). `EntregaDaCotacao` segue o `EntregaDoComparativo`: o `MessageBuilder` fica em `#criar`, com o literal `attachments: [blob.signed_id]` e `content: nil`; a chave de `PONTOS` é `...EntregaDaCotacao#criar`; o `contain_exactly` do `fluxo_assincrono_sem_texto_pronto_spec` ganha o arquivo, e um exemplo novo confere conteúdo nil e anexo. | Guardas leem o código por AST e texto literal. | CI vermelha nas duas guardas. |
| R-P20 | Todo `with_lock` em `CotacaoDeAuto` trava uma cópia lida do banco (`CotacaoDeAuto.find(cotacao.id)` e depois `with_lock`, lição D4-31). **T11 correção 1:** `Gravacao.gravar!` não roda dentro de transação: lê a linha, faz o PUT e o download sem lock, sobe o PDF em duas fases (linha do blob, depois o arquivo) e só então, num lock curto, relê e grava `gravado`/`pdf` se a gravação não mudou desde a leitura (compare-and-set). Conflito: gravação `incerto` (+1, sem plano), `pdf` vazio, PDF baixado apagado e `Justos::Cliente::Erro` `INDISPONIVEL`; `QueryCanceled`/`LockWaitTimeout` no lock curto: o mesmo `INDISPONIVEL`. O T14 chama `gravar!` ANTES do lock dele e, sob o lock, confere que `gravado['gravacao']` é a devolvida (senão recusa como indisponível). | `lock!` em registro sujo levanta; rede dentro de transação prende a conexão e a linha. | Proposta que não sai porque o lock levantou; um PUT concorrente vira "tente de novo". |
| R-P21 | Catálogo do Justos ganha `rodadas: 3`; T5 muda `app/services/autonomia/agents/rodadas_do_turno.rb`: depois de `Ajudantes.rodadas` e `FerramentasProntas.rodadas`, `Contratados.rodadas(agent)` devolve `{ max_rodadas: modelo[:rodadas], max_segundos: FerramentasProntas::PRAZO_DAS_RODADAS, uma_escrita_por_turno: true }` quando o modelo tem `rodadas`; nil para todo o resto (Bia, comum, Lia: zero mudança). Assim vale `UmaEscritaPorTurno` e o R-J4 fica de pé. Instrução (T16): para fechar, chamar `gerar_proposta_seguro_auto` direto com o plano (ela grava); `escolher_plano_seguro_auto` só quando o cliente quer ver outro plano. | Exemplo 2 do HTML ("cota na hora, sem perguntar nada") pede 2 chamadas no turno; hoje seria 1. | Mais um arquivo de núcleo tocado; se o Rodrigo preferir 1 rodada, a renovação volta a perguntar ao cliente. |
| R-P22 | T12: `cliente.entrar` antes dos futuros; cada futuro só faz HTTP (sem ActiveRecord nem `Rails.cache`) dentro de `Rails.application.executor.wrap`; quem espera chama `.value!` dentro de `ActiveSupport::Dependencies.interlock.permit_concurrent_loads`. | Guia de threads do Rails; primeiro `Concurrent::Promises` em `app/`. | Deadlock no dev/test; CI travada por timeout. |
| R-P23 | T12: a idempotência só devolve o resumo guardado quando a cotação achada tem `gravado` **com `chave` e sem `incerto`** (T11 correção 2: o conflito de gravação deixa `gravado` sem plano e com `incerto`); senão (o PUT falhou antes, ou a gravação ficou incerta) roda só `Gravacao.gravar!` nela, sem cotar de novo. Devolvendo o resumo guardado, se o PDF guardado é da gravação atual e `EntregaDaCotacao.saiu?` é false, marca o cartão de novo (R-T11-4). Com o mesmo plano gravado sem `incerto` e `saiu?` true, a ferramenta não grava de novo nem marca cartão (T11 correção 3: `saiu?` reconhece o PDF pelo blob, e a regravação do mesmo plano sem PDF novo mantém o blob). | Senão a repetição diria "já enviado" sem PDF nem plano gravado. | PDF que nunca sai. |
| R-P24 | T12: parâmetro `fora_do_perfil` (enum `aplicativo`, `taxi`, `eletrico`, `blindado`, `gnv`, `pep`), preenchido pelo modelo só quando o cliente contou; conferido **antes** do que falta: recusa `fora_do_perfil` + nota "fora do perfil Justos: <motivo>" e texto de passar, sem chamar a Justos. | Exemplo 6 do HTML pede a nota; só ferramenta posta nota. O modelo interpreta, o servidor só registra. | Passagem sem nota no exemplo 6 (FAIL no ao vivo). |
| R-P25 | T12: com placa ou chassi e algum outro dado faltando, a ferramenta resolve o veículo primeiro (`VeiculoDoAuto.resolver`) e a recusa `dados_da_cotacao_auto` leva também `veiculo: { marca_modelo, ano_modelo }`, ou já recusa `versao_fipe`/`zero_km`/`fora_do_perfil`. Sem CPF não cota. | Exemplos 3 ("Achei: HB20 1.0 Sense, 2022") e 4 do HTML. | Uma consulta de placa a mais por cotação picada. |
| R-P26 | T12: 4xx da cotação (`PEDIDO_INVALIDO`) volta ao modelo com a mensagem da Justos marcada `Recusa::AVISO_DE_DADO_EXTERNO`, sem nota; a instrução (T16) diz: dado errado → pede ao cliente; recusa ou apólice ativa na Justos → passa para a equipe. Spec novo no T12. | Distinguir os dois exigiria interpretar o texto da Justos no servidor (regra de 20/09). | A variante "cotação recusada" do exemplo 9 passa sem nota. |
| R-P27 | T15 roda depois do T7. | Consulta `CotacaoDeAuto`. | Constante inexistente. |
| R-P28 | T16: o spec das ferramentas citadas usa `split` + `end_with?('_seguro_auto')` (palavras sem pontuação nas pontas), sem regex. | Regra de 20/09. | Revisor reprova o spec. |
| R-P29 | T17 parte do rascunho existente (`base/*.md` + `base-report.md`): conferir contra as fontes em `.superpowers/sdd/justos/oficial/` (CG anual v4 e FAQ `p1.json`/`p2.json`) e `.superpowers/sdd/justos/pesquisa-justos.md`; aplicar o ledger: sem "Pix Automático só para quem tem 1 carro" e sem os números do Reclame Aqui ("reputação: consulte o Reclame Aqui"). A divergência com a seção 8 do HTML (que cita RA1000 e nota 8,3) e a fonte dos 12 acionamentos (comunicado, não artigo da central) vão no pedido de merge. | Ledger "base sem afirmação de fonte fraca"; rascunho já pago em tempo. | Argumento de venda um pouco mais fraco. |
| R-P30 | O descritor troca `rota` por `destino: modelo => ({ name, params })` (Universal: `{ name: 'autonomia_contratado_modelo', params: { modelo } }`; Justos: `{ name: 'autonomia_contratado_justos' }`); `components/CriarEmPassos.vue` entra no T4 e navega por `descritorDe(modelo).destino(modelo)`. | A rota do Justos não tem `:modelo`. | Aviso do vue-router e navegação errada. |
| R-P31 | T18: rota com `meta: { ...agentsManageMeta, featureFlag: FEATURE_FLAGS.AGENTE_SEGURO_AUTO_JUSTOS }` e `beforeEnter: [ensureAutonomiaEnabled, comFlags(FEATURE_FLAGS.AGENTE_SEGURO_AUTO_JUSTOS)]`; `conferirAcesso(agentId, campos)` manda o objeto como veio (a Bia segue mandando `{ login, senha }`, spec dela intocado); `utils/contratado.js` ganha `comissao_fora_da_faixa` e `acesso_pendente`. | Padrão da rota da Universal; compatibilidade. | Rota sem a guarda da Autonomia; erro genérico na tela. |
| R-P32 | Texto pt novo com "ganh"/"perd" (front e back) ganha decisão em `scripts/i18n-pacotes/fora-do-pacote.json` com o motivo ("cobertura de seguro auto, não resultado de venda"); `pnpm i18n:fork:check` local antes do commit (T5, T10, T18). | Trava de cobertura #1550. | CI vermelha no i18n. |
| R-P33 | O teto da C12 vale para arquivo novo. Em arquivo existente que já está no `.rubocop_todo.yml` (`responder.rb`, `chunked_delivery_job.rb`), só as linhas da tarefa; nada de extrair o arquivo inteiro. | O revisor leria 1.079 linhas como violação. | Refatoração fora do escopo. |
| R-P34 | O PR2 registra que o HTML (seção 10) lista 3 ferramentas e o plano tem 4 (`escolher_plano_seguro_auto`, R-J4), porque o aceite 9 ("ao escolher outra opção recebe o PDF dela") pede o PUT fora da simulação. | Autoridade do HTML; divergência explícita, não escondida. | Rodrigo descobre a 4ª ferramenta só no teste ao vivo. |


---

### 0.9 Rulings da parada do T16 (coordenador, 28/11) — vencem o texto das tarefas

Causa raiz da parada: a instrução foi escrita antes das ferramentas e virou alvo móvel. Por isso:

- **R-C1:** a versão final do T16 roda **depois do T14**, contra as assinaturas, parâmetros e recusas reais do código.
  O rascunho já commitado é o ponto de partida. Ordem nova do PR2: T8, T9, T10, T15, T17, T11, T12, T13, T14, T16, T18, T19.
- **R-C2:** os blocos "Contrato T12/T14" do ledger (`.superpowers/sdd/justos/progress.md`), escritos nas rodadas do T16,
  são requisito do T12 e do T14.
- **R-C3:** `manter_plano` vale para **qualquer** plano escolhido pelo cliente (padrão, personalizado ou ajuste). Recotar
  por dado novo ou cotação vencida grava e manda o PDF do plano escolhido, nunca volta ao Completo.
- **R-C4:** para fechar um plano diferente do plano do último PDF, o agente chama `escolher_plano_seguro_auto` antes do
  resumo (o cliente vê o PDF e o preço do que compra). `gerar_proposta_seguro_auto` continua gravando o plano escolhido
  antes do convert.
- **R-C5:** correção depois da proposta: `gerar_proposta_seguro_auto` detecta a proposta guardada com chave diferente e
  devolve `proposta_ja_gerada` com nota e passagem pela Atribuição, qualquer que seja `cliente_confirmou_resumo`.
- **R-C6:** "quanto fica por mês?" é pergunta de parcela (resposta: a parcela do anual em 10x), não pedido do mensal.

## 1. Global Constraints (valem para TODA tarefa; o revisor reprova o que violar)

1. **Repo PÚBLICO.** Nada de dado pessoal real, credencial, endereço do serviço de token, broker_id ou CNPJ real em
   código, spec, fixture, commit, PR ou log. Fixtures só as anonimizadas (`.superpowers/sdd/justos/fixtures/`, copiadas em
   T6). Endereços da Justos que não são públicos só em variável de ambiente.
2. **Sem regex para interpretar linguagem** (regra de 20/09). O modelo interpreta o cliente e preenche campos
   estruturados (enum, inteiro, booleano); o servidor só confere contra a lista da API. Fora disso, regex também não é
   padrão: dígitos com `delete('^0-9')`, comparação com `start_with?`/`include?`/`==`, datas com `Date.strptime`/`Date.iso8601`.
   Se achar que precisa de regex, pare e pergunte (não decida sozinho).
3. **Sem `<select>` nativo.** Toda escolha usa `components-next/choice-select/ChoiceSelect.vue`. Tailwind só (sem CSS
   próprio, scoped ou inline). Composition API com `<script setup>`. Sem texto solto no template.
4. **i18n:** front em `app/javascript/dashboard/i18n/locale/{en,pt_BR}/agents.json` (catálogo do fork: en + pt_BR juntos,
   `docs/i18n/fork-translations.md`, rodar `pnpm i18n:fork:check`); back em `config/locales/en.yml` + `pt_BR.yml` (chaves
   do fork em catálogo compartilhado: en + pt_BR juntos) e `config/locales/autonomia_contratados_liberados.{en,pt_BR}.yml`.
5. **A Lia (`insurance_quote`) fica intocada:** nenhum arquivo de `app/services/autonomia/insurance/quote_agent/`,
   `NAT/insurance_quote*`, `SVC/specialists/` é editado. O que se copia dela vira arquivo próprio do contratado.
6. **Chave de IA só da conta** (`Contratados::Base.chave_da_conta`). Nenhuma chamada paga com a chave da instalação.
   Nenhum spec chama IA paga nem a Justos (WebMock em tudo).
7. **Ferramenta marca, o turno posta.** Nenhuma ferramenta cria mensagem. O PDF sai por cartão do turno
   (`Operate::CartoesDoTurno`), o link como botão pelo caminho da interação (como a Bia).
8. **Fora do retorno ao modelo, de log e de banco em claro:** comissão (`commission`, `commission_amount`,
   `broker_commission`, `price_breakdown`), nome/nascimento/sexo achados pelo CPF (do segurado e do condutor principal),
   CPF, e-mail, telefone, placa e chassi. Faça `slice` explícito de cada resposta da Justos; nunca guarde a resposta
   "como veio". Dado pessoal no banco só em coluna cifrada (`encrypts`). Log: só nome da chamada, status e ms.
   Exceção aceita pelo produto (R-P18): o PDF da cotação da Justos, que traz o nome achado pelo CPF, vai como anexo da
   mensagem ao cliente (como o comparativo e o voucher da Bia); o blob que não virou mensagem é varrido em 30 min (T11).
9. **Rescue só de erros conhecidos.** Rede: a lista `FALHAS_DE_REDE` do `Universal::Cliente`
   (`app/services/autonomia/seguradoras/universal/cliente.rb:21-23`) → `indisponivel`. `RecordInvalid` sobe. Proibido
   `rescue StandardError` novo (o que existe no código copiado da Lia vira lista explícita). Única exceção (R-P18): o
   `marcar_recusado` do `FalhasDoAuto` (marcação de melhor esforço dentro de uma falha) resgata
   `ActiveRecord::ActiveRecordError`, que inclui `RecordInvalid`, e loga a classe.
10. **Recusa sempre por `recusar`/`error` da `Native::Base` ou por `Tools::Recusa.registrar`**, com código do catálogo
    (`Tools::Recusa::MOTIVOS`) e gatilho no `recusa_registro_spec`. Log que não é recusa (R-P9): método privado local
    (nunca chamado `registrar`) que chama `Autonomia::Agents::Operate::TelemetriaDoTurno.registrar(...)` com receptor por
    extenso ou `Rails.logger.info/warn` com a tag `[autonomia][seguro_auto]` e só ids, classe e código. Não existe helper
    `rastrear` compartilhado. Nenhum método chamado `registrar`, `recusar`, `para_modelo`, `recusa`, `conferencia` ou
    `error` sem receptor (ou com `self`/`Recusa`) que não seja recusa de verdade (`VarreduraDeRecusas::REGISTRADORES`).
    Arquivo novo em `app/services/autonomia/agents` ou `app/jobs/autonomia/agents` tem basename único nessas pastas
    (R-P8: o id da saída de recusa é `basename#metodo#ordem` e precisa ser único).
11. **Hash com chave string passado a método com kwargs vai entre `{ }`** (`metodo({ 'a' => 1 })`), lição D4-28.
12. **ClassLength/MethodLength:** extrair classe, nunca espremer nem desligar o cop. Arquivo **novo** ≤ ~200 linhas.
    Arquivo existente que já está no `.rubocop_todo.yml` (`responder.rb`, `chunked_delivery_job.rb`) recebe só as linhas
    da tarefa, sem extrair o arquivo inteiro (R-P33).
13. **Migrations com timestamp real** (`date +%Y%m%d%H%M%S` na hora de criar), nunca arredondado. `db/schema.rb`
    atualizado à mão com a mesma versão.
14. **Bia sem mudança de comportamento.** Nenhum texto, instrução, base, ferramenta ou fluxo da Universal muda. Specs da
    Bia ficam intocados ou recebem só ajuste mecânico listado na tarefa (troca de constante, nome de método).
15. **Validação local permitida:** `ruby -c <arquivo>`, rubocop arquivo por arquivo com Ruby 3.4.4
    (memória "Rubocop local sem Ruby 3.4.13"), `pnpm eslint <arquivos>`, `pnpm i18n:fork:check`, `pnpm central:check`,
    `pnpm guia:check`. **Proibido** rspec, vitest, build e `pnpm guia:build` local (o gerado vem do artefato da CI).
    Depois de `rubocop -a`/`eslint --fix`: `git diff`, ler o que a máquina mudou.
16. **Commits:** o implementador da tarefa commita; as tarefas rodam em sequência, um committer por vez (ledger, R-P1).
    Nunca encadear validação e commit. `git add` só com caminhos explícitos de arquivo, nunca `-A`, `.` ou pasta (R-P4):
    `SVC/contratados/seguro_auto_justos/base/*.md` existe não rastreado na worktree e só entra no commit do T17.
17. **Sem chamada à Justos real** em nenhum passo de implementação. Proposta real só pela Orquestração com OK do Rodrigo.
18. **Só anual.** Nenhum caminho do código manda `policy_type` diferente de `"annual"` no PUT e no convert; nenhum preço
    mostrado vem de `plans[].price`, `plans[].annual_price` ou do `price` do PUT (são mensais).
19. **Aprovações do Rodrigo vão no pedido de merge** (ledger, R-P2): texto da instrução (T16), telas (T18) e OK de
    gasto da base (T17). Nenhuma tarefa espera aprovação para implementar; telas seguem o desenho já aprovado da Bia e
    passam pelo diretor de arte com prints reais antes de "pronto".

---

## 2. Decisões de arquitetura (resumo; justificativa na seção 7)

| Tema | Decisão |
|---|---|
| Credencial da Justos | Mesmas colunas cifradas `login`/`senha` do acesso, com um **mapa por fornecedor** (`Seguradoras::Fornecedores`): Justos `broker_id → :login`, `cnpj → :senha`. Sem migration de credencial, Bia intacta. |
| Comissão | Coluna nova `comissao_percentual` (smallint, nula = padrão 10) em `autonomia_acessos_da_seguradora`. Escrita só por administrador, só na tela; leitura só para administrador. |
| Estado da cotação | Tabela nova `autonomia_cotacoes_de_auto` (dado pessoal numa coluna cifrada `dados_pessoais`), com FK, índices e `ExclusaoDaConta`. |
| Ferramentas | 4: `cotar_seguro_auto`, `simular_seguro_auto` (só lê na Justos, repetível), `escolher_plano_seguro_auto` (grava anual + PDF), `gerar_proposta_seguro_auto`. |
| PDF da cotação | Baixado **dentro da ferramenta**, logo depois do PUT anual, gravado como blob com finalidade própria; o cartão do turno anexa esse blob. `pdf_vai_junto` é verdade. |
| Ordem PDF × texto | Cartão com `posicao: 'antes'` (aceite: "PDF seguido das 3 opções"). A ordem é a do CANAL, garantida pela confirmação dele, nunca por espera fixa (precedente #1479: `SaidaDaMensagem`, `EnviarCartoesJob#depois_de`): o turno com cartão `antes` vai sempre pela cadeia de pedaços; o pedaço 0 posta o PDF sob o lock (com as guardas do pedaço) e só posta o texto quando `SaidaDaMensagem.estado(pdf)` é `:saiu`; pendente, reagenda o pedaço 0 em ESPERA (3 s) até o TETO (60 s) contado do PDF; `:falhou` ou passou do TETO, o texto sai assim mesmo com `fala_degradada`. Fora da cadeia (turno da passagem, que é o 1º turno quando a conversa chega ao agente; turnos de evento; resposta sem pedaço) a mesma garantia no próprio turno (correção 2): o PDF sai sob o lock com as guardas da hora de postar, o turno lê o estado do canal a cada 1 s até `:saiu`, `:falhou` ou o `TETO_NO_TURNO` de 20 s (abaixo dos 25 s do desligamento do Sidekiq; a cadeia segue com 60 s), soltando a conexão do pool antes de cada pausa (`ConexaoDoBanco.soltar`, como a `ConsultaNoTurno`), e só então o texto sai pelo `post_reply!` da classe. PDF em nota privada conta como saído. Cartões sem `posicao` seguem como hoje (Bia). **Limite aceito (correção 3, registrar no PR):** o turno de evento não reconhece turno superado; o texto do evento pode sair depois do texto de um turno novo do cliente (corrida que já existia; a espera pelo PDF alarga a janela). (T11 correções 1, 2 e 3) |
| Releitura da apólice | `Contratados::AnexosAnteriores` (arquivo próprio, desenho do `Specialists::Materia`): PDFs anteriores sempre (até 3); fotos anteriores (até 2) só enquanto a conversa não tem cotação de auto deste agente. Ligado por modelo (`rele_anexos: true`). |
| Rota da tela | Rota nova `autonomia_contratado_justos` (`agents/prontos/seguro_auto_justos`) com a flag do Justos, antes da genérica. |

---

## 3. PR1 — "núcleo": o catálogo aceita um segundo modelo (4 tarefas)

**Critério do PR1:** a Bia continua igual (specs dela intocados ou só com o ajuste mecânico listado) e um spec prova que a
base dela não é re-semeada (versão inalterada). Nenhum arquivo do Justos entra no PR1.

### T1 — Base oficial por modelo (PR1)

**Arquivos**
- Modificar `SVC/contratados/base.rb`, `SVC/contratados.rb` (só a chave nova `referencia_da_base`),
  `app/jobs/autonomia/agents/contratados/base_em_dia_job.rb`, `app/jobs/autonomia/agents/contratados/semear_base_job.rb`.
- Specs: modificar `spec/services/autonomia/agents/contratados/base_spec.rb`,
  `spec/jobs/autonomia/agents/contratados/base_em_dia_job_spec.rb`, `spec/jobs/autonomia/agents/contratados/semear_base_job_spec.rb`;
  criar `spec/services/autonomia/agents/contratados/base_por_modelo_spec.rb`.

**Passos**
1. Em `MODELOS['seguro_viagem_universal']` (`contratados.rb:20-36`) acrescentar `referencia_da_base: 'Base oficial Universal'`.
2. Em `base.rb` remover `MODELO`, `PASTA`, `REFERENCIA` e `VERSAO` (linhas 11-13 e 173). Criar:
   - `pasta(chave) -> Pathname` = `Autonomia::Agents::Contratados::MODELOS.fetch(chave)[:pasta].join('base')`;
   - `VERSOES = Autonomia::Agents::Contratados::MODELOS.keys.to_h { |chave| [chave, versao_de(pasta(chave))] }.freeze`
     (no fim do módulo, como `VERSAO` hoje). O módulo é compacto (`module Autonomia::Agents::Contratados::Base`): dentro
     dele, `MODELOS` sem prefixo não resolve; sempre por extenso (R-P6);
   - `versao(chave) -> String` = `VERSOES.fetch(chave)`;
   - `modelo_do(agent) -> String|nil` = `Contratados.marca(agent)&.dig('modelo')`.
3. `em_dia?(agent)` compara com `versao(modelo_do(agent))`; `semear!(agent, pasta: nil)` usa
   `pasta || self.pasta(modelo_do(agent))` (o kwarg sombreia o método);
   `semear_se_preciso!` usa `pasta(modelo_do(atual))`; `criar_fonte!` usa `MODELOS.fetch(modelo)[:referencia_da_base]`;
   `semear_sem_trava!(agent, pasta)` grava `versao_de(pasta)` (como hoje).
4. Parciais por versão do modelo: `anotar_parcial!(agent)`/`parciais_esgotadas?(agent)`/`chave_das_parciais(agent)`
   recebem o **agente** e montam
   `"#{PARCIAIS}#{agent.id}:#{versao(modelo_do(agent))}"`. Atualizar os chamadores (`base_em_dia_job.rb:17`,
   `semear_base_job.rb:17`).
5. `BaseEmDiaJob#desatualizados` (hoje compara todos com a versão da Universal, `base_em_dia_job.rb:25-31`): uma condição
   por modelo, unidas por `.or`: `modelo = chave AND versão IS DISTINCT FROM versao(chave)`. **Sem isso, todo agente de
   outro modelo entra na fila a cada hora e paga embedding.**
6. Ajuste mecânico dos specs da Bia: `described_class::VERSAO` → `described_class.versao('seguro_viagem_universal')`,
   `described_class::PASTA` → `described_class.pasta('seguro_viagem_universal')`, `stub_const('...Base::VERSAO', x)` →
   `allow(Base).to receive(:versao).and_return(x)`, `stub_const('...Base::PASTA', p)` → `allow(Base).to receive(:pasta).and_return(p)`,
   `anotar_parcial!(agente.id)` → `anotar_parcial!(agente)`, `chave_das_parciais(x.id)` → `chave_das_parciais(x)`
   (`base_em_dia_job_spec.rb:97,102,108,109`, `semear_base_job_spec.rb:100`), `parciais_esgotadas?(x.id)` →
   `parciais_esgotadas?(x)` (`semear_base_job_spec.rb:106,109,119`). Nada além disso.

**Specs novos (`base_por_modelo_spec.rb`)** — com um 2º modelo de teste via `stub_const` de `MODELOS` (entrada copiada
da Universal com `pasta` num `Dir.mktmpdir` com 2 blocos `###`, `referencia_da_base: 'Base de teste'`) e
`allow(Base).to receive(:versao).and_call_original` seguido de
`allow(Base).to receive(:versao).with('modelo_teste').and_return(Base.versao_de(tmp))` (sem o `and_call_original`, a
chamada de `versao` da Universal quebra o dublê; R-P6):
- `versão da Universal é a do arquivo e não mudou neste épico` — compara `Base.versao('seguro_viagem_universal')` com uma
  **constante dourada** de 16 caracteres calculada pelo implementador com Ruby puro
  (`ruby -rdigest -e 'p Digest::SHA256.hexdigest(Dir["app/services/autonomia/agents/contratados/seguro_viagem_universal/base/*.md"].sort.map { File.read(_1) }.join("\n"))[0,16]'`).
  Prova: nada deste épico tocou a base da Bia (R8).
- `BaseEmDiaJob não enfileira o contratado da Universal em dia quando existe outro modelo` — dois agentes (Universal com
  `contratado_base_versao` = versão atual; teste com versão velha): só o de teste é enfileirado (R8).
- `agente de outro modelo em dia não volta para a fila` (versão do modelo de teste gravada).
- `semear! do agente de outro modelo usa a pasta e a referência dele` — `EmbeddingService` dublado, chave da conta
  dublada; a fonte criada tem `reference: 'Base de teste'` e o conteúdo dos blocos do tmp (nunca os da Universal).
- `parcial contada por versão do modelo do agente` — esgotar parciais do agente de teste não esgota o da Universal.

**Guardas B3:** nenhuma. **Pronto quando:** `ruby -c` e rubocop limpos nos 4 arquivos; os specs listados escritos; só
os ajustes mecânicos do passo 6 nos specs da Bia.

### T2 — Acesso ao fornecedor despachado por fornecedor (PR1)

**Arquivos**
- Criar `app/services/autonomia/seguradoras/fornecedores.rb`, `app/services/autonomia/seguradoras/universal/conferencia.rb`.
- Modificar `SVC/contratados/conferir_acesso.rb`, `app/models/autonomia/agents/acesso_da_seguradora.rb`,
  `app/controllers/api/v1/accounts/autonomia/agents/acesso_da_seguradora_controller.rb`.
- Specs: criar `spec/services/autonomia/seguradoras/fornecedores_spec.rb`,
  `spec/services/autonomia/seguradoras/universal/conferencia_spec.rb`; acrescentar exemplos (sem mudar os existentes) em
  `spec/models/autonomia/agents/acesso_da_seguradora_spec.rb` e no spec do controller do acesso; ajuste mecânico listado
  (R-P7) em `spec/services/autonomia/agents/contratados/conferir_acesso_spec.rb` (passo 3).

**Passos**
1. `Fornecedores` (módulo, `module_function`), registro único:
   ```ruby
   CATALOGO = {
     'universal' => { campos: [{ nome: 'login', coluna: :login }, { nome: 'senha', coluna: :senha, segredo: true }],
                      codigos: Autonomia::Seguradoras::Universal::Codigos::TODOS,
                      conferencia: 'Autonomia::Seguradoras::Universal::Conferencia' }
   }.freeze
   def chaves; def campos(fornecedor); def codigos(fornecedor); def conferencia(fornecedor) # constantize
   def do_modelo(chave_do_modelo) # Contratados::MODELOS.fetch(chave)[:seguradora]
   ```
   `campos(f)` devolve a lista; `nome` é o nome do parâmetro na API e na tela; `coluna` é a coluna cifrada do acesso.
2. `Universal::Conferencia.new(credenciais).call -> { estado:, motivo:, capacidades: }` (sem `conferido_em`): move para
   cá `CAPACIDADES`, `ESTADO_POR_CODIGO`, `capacidades_de` e o corpo de `resultado` de `conferir_acesso.rb:11-18,64-74`.
   `credenciais` é `{ 'login' => ..., 'senha' => ... }`.
3. `ConferirAcesso.new(agent:, comissao_percentual: nil, **credenciais)`: os kwargs `login:`/`senha:` de hoje continuam
   funcionando (os specs da Bia ficam intocados). `resultado` = `Fornecedores.conferencia(fornecedor).new(credenciais).call`
   + `conferido_em: Time.current`. `gravar!` escreve cada campo na `coluna` do mapa (`acesso.public_send("#{coluna}=", valor)`),
   grava `acesso.seguradora = fornecedor` e, quando `comissao_percentual` não é nil, `acesso.comissao_percentual`
   (a coluna nasce no T7; até lá o argumento fica sem uso e é nil — **não** referenciar a coluna antes do T7: atribuir só
   `if comissao_percentual`). `ESTADO_PADRAO` fica em `ConferirAcesso` (o controller o usa). `fornecedor` =
   `Fornecedores.do_modelo(Contratados.marca(agent)['modelo'])`, sem fallback para `'universal'` (R-P7).
   `credenciais` chega com chave símbolo e vai à conferência com chave string (`transform_keys(&:to_s)`).
   **Ajuste mecânico listado (R-P7)** em `spec/services/autonomia/agents/contratados/conferir_acesso_spec.rb`: o
   `let(:contratado)` passa a `agent_type: 'sdr'` com `config: { 'contratado' => { 'modelo' => 'seguro_viagem_universal',
   'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo', 'sobre_corretora' => '' } }` (como
   `base_spec.rb:5-11`). Hoje ele nasce `custom` sem marca, e `marca(agent)['modelo']` daria `NoMethodError`.
4. `AcessoDaSeguradora`: `SEGURADORAS` = `Fornecedores.chaves`; `validates :motivo, inclusion` por fornecedor
   (`validate :motivo_do_fornecedor` com `Fornecedores.codigos(seguradora)`). `derivar_login_dica` igual.
5. Controller: `credenciais` = `params.permit(*Fornecedores.campos(f).map { _1[:nome] })`, com `strip` em campo sem
   `segredo` e valor cru no campo `segredo` (como hoje a senha). Faltando campo → `render_acesso_incompleto(nome_do_primeiro_vazio)`
   (Universal continua `login`/`senha`). Chamar `ConferirAcesso.new(agent: @agent, **credenciais.transform_keys(&:to_sym))`.
   **Não** mexer em `show` nem nos filtros de log.

**Specs novos**
- `fornecedores_spec`: `campos('universal')` são login/senha nas colunas login/senha; `do_modelo('seguro_viagem_universal') == 'universal'`;
  `conferencia('universal') == Universal::Conferencia`.
- `conferencia_spec` (WebMock no Setup da Universal, como o spec atual de `ConferirAcesso`): 200 → `ok` com
  `tarifa_acordo`; 401 → `recusado`/`acesso_recusado`; timeout → `nao_conferido`/`indisponivel`.
- modelo: `motivo de outro fornecedor é inválido` (com fornecedor de teste via `stub_const` de `Fornecedores::CATALOGO`).
- controller: `só os campos do fornecedor do modelo passam` (param extra `broker_id` é ignorado para a Universal).

**Guardas B3:** `automacao/acoes_permitidas_spec` e `formatos_spec` não mudam (o POST do acesso é só tela). **Pronto
quando:** specs atuais do model e do controller passam **sem edição**; o de `ConferirAcesso` só com o ajuste mecânico do
R-P7 (a CI confirma); novos escritos.

### T3 — Catálogo e porta genéricos (PR1) — depois do T1

**Arquivos**
- Modificar `SVC/contratados.rb`; mover `NAT/seguro_viagem/porta_do_contratado.rb` para `NAT/porta_do_contratado.rb`
  (`Autonomia::Agents::Tools::Native::PortaDoContratado`) e trocar o `include` nas 6 ferramentas da Bia
  (`NAT/{cotar_seguro_viagem,detalhes_da_cotacao,gerar_proposta_seguro_viagem,situacao_do_pagamento,segunda_via_do_voucher,coberturas_dos_planos}.rb`;
  hoje elas usam a forma curta `include SeguroViagem::PortaDoContratado`) e o comentário de `SVC/tools/registry.rb:70`.
- Specs: mover/renomear o spec da porta se existir (`git grep -ln PortaDoContratado -- spec`), ajuste mecânico do nome;
  acrescentar exemplos em `spec/services/autonomia/agents/contratados_spec.rb` (ou o spec do catálogo existente).

**Passos**
1. `liberado?` (`contratados.rb:76-85`): as duas flags das prontas só entram quando `modelo[:prontas].present?`
   (`prontas_ligadas?(account, modelo)`). Universal tem prontas → mesma regra de hoje.
2. Catálogo: documentar no comentário as chaves opcionais que o PR2 usa: `referencia_da_base` (T1), `rele_anexos`
   (T15, padrão ausente = false). Nenhuma outra mudança na entrada da Universal.
3. Porta: só renomeia o namespace; o corpo (`porta_do_contratado.rb:8-15`) não muda.

**Specs novos:** `modelo sem prontas não exige as flags das prontas` (catálogo de teste via `stub_const`); `modelo com
prontas continua exigindo agente_ferramentas_prontas e as consultas` (Universal).

**Guardas B3:** `base_escreve_declarado_spec` (as 6 ferramentas continuam declarando `escreve?`). **Pronto quando:**
`git grep -n "PortaDoContratado" -- app spec` só acha `Native::PortaDoContratado`; specs da Bia só com o ajuste de namespace.

### T4 — Tela por modelo (PR1)

**Arquivos**
- Modificar `TELA/constants/contratados.js`, `TELA/components/ContratadoCartao.vue`, `TELA/pages/ContratadoModeloPage.vue`,
  `TELA/components/pagina/GavetaDoContratado.vue`, `TELA/components/CriarEmPassos.vue` (navegação, linha 176; R-P30),
  `TELA/composables/useContratados.js` (só se filtrar por modelo
  conhecido), `TELA/components/pagina/ContratadoNaPagina.vue` (só se tiver texto do login preso à Universal).
- Spec: criar `TELA/specs/contratados/descritoresDosContratados.spec.js`.

**Passos**
1. `constants/contratados.js`: manter `MODELO_UNIVERSAL` e `MODELOS_CONTRATADOS`; criar
   ```js
   export const ACESSO_USUARIO_E_SENHA = 'usuario_e_senha';
   export const DESCRITORES = {
     [MODELO_UNIVERSAL]: { icone: 'i-lucide-plane', prefixo: 'AGENTS.CONTRATADOS', acesso: ACESSO_USUARIO_E_SENHA,
                           destino: modelo => ({ name: 'autonomia_contratado_modelo', params: { modelo } }) },
   };
   export const MODELOS_CONTRATADOS = Object.keys(DESCRITORES);
   export const descritorDe = modelo => DESCRITORES[modelo] || null;
   ```
   O `prefixo` da Universal é o de hoje: **nenhuma chave de i18n muda de lugar** (os specs da Bia que leem texto ficam
   iguais). O próximo modelo terá prefixo próprio com a mesma forma (`MODELO.*`, `CARTAO.*`, `ACESSO.*`).
2. `ContratadoCartao.vue`: `TEXTOS` vira leitura do descritor (`t(`${prefixo}.CARTAO.TITULO`)` etc., ícone do descritor).
3. `ContratadoModeloPage.vue`: toda chave `AGENTS.CONTRATADOS.MODELO.*` vira `${prefixo}.MODELO.*` (mesmos sufixos, mesma
   quantidade de itens e de falas). `CONTRATAR.*`, `PLANO.*`, `ERRO.*` (genéricos) ficam.
4. `GavetaDoContratado.vue`: `const FORMULARIOS_DO_ACESSO = { [ACESSO_USUARIO_E_SENHA]: AcessoDaSeguradoraForm }` e
   `<component :is>` pelo `descritorDe(agente.contratado.modelo).acesso`. `AcessoDaSeguradoraForm.vue` **não muda**.
5. Onde a tela navega para a página do modelo (`CriarEmPassos.vue:176`, `router.push({ name: 'autonomia_contratado_modelo',
   params: { modelo } })`), usar `router.push(descritorDe(modelo).destino(modelo))` (R-P30: a rota do Justos, no T18, não
   tem `:modelo`).

**Spec novo:** `todo modelo de MODELOS_CONTRATADOS tem ícone, prefixo, destino com nome de rota registrada e formulário
de acesso conhecido`.

**Guardas B3:** email protection lint (`max-warnings 0`) nos arquivos tocados; vitest de `modules` (rota não muda).
**Pronto quando:** `pnpm eslint` limpo nos arquivos tocados; nenhum spec da Bia editado.

**Ordem PR1 (em sequência, um committer por vez, R-P1):** T1 → T2 → T4 → T3 (T3 toca `contratados.rb` depois do T1).

---

## 4. PR2 — "agente Justos" (15 tarefas)

### Contratos comuns do PR2 (fixos; toda tarefa usa estes nomes)

**Catálogo (`SVC/contratados.rb`)**
```ruby
'seguro_auto_justos' => {
  flag: 'agente_seguro_auto_justos', agent_type: 'sdr',
  pasta: Pathname.new(__dir__).join('contratados', 'seguro_auto_justos'), arquivo: 'instrucao.md',
  referencia_da_base: 'Base oficial Justos',
  ferramentas_nativas: %w[cotar_seguro_auto simular_seguro_auto escolher_plano_seguro_auto gerar_proposta_seguro_auto],
  prontas: [], seguradora: 'justos', rele_anexos: true, rodadas: 3,
  segmento: { nicho: Autonomia::Agents::Nicho::SEGUROS, perfil: 'corretora' }.freeze,
  conversa: CONVERSA_DO_PR1.merge('humanize_delivery' => true, 'voice_reply' => true),
  dias_gratis: 7, preco_mensal_centavos: 19_700, moeda: 'BRL'
}.freeze
```

**Fornecedor (`Seguradoras::Fornecedores::CATALOGO['justos']`)**
`campos: [{ nome: 'broker_id', coluna: :login }, { nome: 'cnpj', coluna: :senha }]`, `codigos: Justos::Codigos::TODOS`,
`conferencia: 'Autonomia::Seguradoras::Justos::Conferencia'`, `comissao: { faixa: 10..25, padrao: 10 }`. Leitura da
comissão só por `Fornecedores.comissao(fornecedor)` (nil na Universal; criado no T5, R-P10).

**Variáveis de ambiente** (nunca no código; `.env.example` comentado, sem valor real):
`JUSTOS_TOKEN_URL` (serviço que assina o JWT do parceiro), `JUSTOS_ISS` (padrão `hub2you`),
`JUSTOS_API_URL` (padrão `https://api.justos.com.br`), `JUSTOS_PDF_COTACAO_URL`.

**Forma das opções** (R-P12): `Cliente#cotar` já devolve `opcoes = { peril => [{ 'slug', 'coverage_amount',
'deductible' }] }`, lidas de `coverages_available[peril]['peril_options']` (a API aninha cada peril num hash com `name`,
`slug`, `description`, `mandatory`, `peril_options`). Toda peça abaixo lê essa forma.

**Chaves das opções do cliente → slugs da Justos** (`NAT/seguro_auto/coberturas_pedidas.rb`):

| Campo (`coberturas.*`) | Tipo | Peril | Como o servidor escolhe |
|---|---|---|---|
| `danos_materiais`, `danos_corporais`, `danos_morais`, `morte_e_invalidez` | string: mil reais (`"300"`) ou `"maximo"` | `danos-materiais`, `danos-corporais`, `danos-morais`, `morte-e-invalidez` | `coverage_amount` das opções da cotação: maior ≤ pedido; abaixo da menor → menor; `maximo` → maior |
| `colisao` | enum `perda_total`/`majorada`/`basica`/`reduzida`/`maximo` | `colisao-e-desastres-naturais` | `COLISAO = { 'perda_total' => 'collision-total-loss', 'majorada' => 'franquia-10', 'basica' => 'franquia-7.5', 'reduzida' => 'franquia-5' }` (R-P16; na fixture o dedutível cai de 22.826 para 7.596) e `FRANQUIAS = { 'collision-total-loss' => 1, 'franquia-10' => 2, 'franquia-7.5' => 3, 'franquia-5' => 4 }` (ordem de cobertura); pedido indisponível → o maior disponível abaixo; `maximo` → o de maior ordem disponível |
| `carro_reserva` | string: dias (`"30"`) ou `"maximo"` | `backup-car` | tabela `DIAS = { 'backup-car-7days' => 7, 'backup-car-21days' => 21, 'backup-car-30days' => 30 }`, só slugs presentes na cotação; maior ≤ pedido; abaixo → menor |
| `incendio` | enum `perda_total`/`total_e_parcial` | `incendio` | `{ 'fire-total-loss' => 1, 'fire-partial-loss' => 2 }` |
| `vidros`, `lataria`, `buracos`, `residencial` | boolean | `assistencia-vidros`, `assistencia-lataria-e-pintura`, `assistencia-contra-buracos`, `home-assistance` | true → a única opção; false → `nil` |
| (sempre) | — | `roubo-e-furto`, `assistencia-24h` | sempre a opção da cotação (obrigatória/base de todos os planos) |

Cada ajuste vira `{ 'cobertura' => campo, 'pedido' => valor_como_veio, 'usado' => rotulo_do_usado }` em `ajustes`.
Opção inexistente nesta cotação → ajuste com `usado: nil` e motivo "não disponível para este carro". Os nomes de
slug são dados da API, não texto do cliente: comparação por igualdade (`==`), nunca regex.

**Chaves dos planos** (`NAT/seguro_auto/planos_do_auto.rb`, R-P8): `'Roubo e Furto' => 'roubo_e_furto'`,
`'Roubo e Furto + Terceiros' => 'terceiros'`, `'Completo' => 'completo'` (igualdade exata do `name` da API; nome
desconhecido → `"plano_#{i + 1}"`); personalizado da cotação → `'personalizado'`; simulações → `'ajuste_1'`, `'ajuste_2'`…
(no máximo 10 guardadas; a mais velha sai).

**Preço** (`NAT/seguro_auto/precos.rb`), sempre de `POST /pricing` → `annual` (o cliente devolve só o fatiado
`{ 'total', 'installments' => [{ 'months', 'amount', 'total_amount' }] }`; quem chama aplica `Precos.de`, R-P11):
`{ 'total' => annual.total, 'a_vista' => installments[months=1].total_amount, 'faixas' => [{ 'de' => 1, 'ate' => 1, 'total' => …, 'parcela' => … }, { 'de' => 2, 'ate' => 4, … }, { 'de' => 5, 'ate' => 10, … }], 'max_parcelas' => maior months }`
— faixas = meses consecutivos com o mesmo `total_amount`; `parcela` = `amount` do maior `months` da faixa. Só
`months`, `amount`, `total_amount` são lidos (nunca `commission_amount`, `premium_amount`, `discount`). Todo valor
arredondado a centavos com `BigDecimal(valor.to_s).round(2)` (a fixture traz `amount: 345.408`; R-P16).

**Estado (`Autonomia::Agents::CotacaoDeAuto`, tabela `autonomia_cotacoes_de_auto`)**

| Coluna | Tipo | Conteúdo |
|---|---|---|
| `account_id`, `conversation_id`, `autonomia_agent_id` | FKs (conversa e agente em cascata; conta sem cascata) | como `autonomia_cotacoes_de_viagem` |
| `quote_id` | string not null | da Justos |
| `chave_do_pedido` | string not null | HMAC do pedido canônico (idempotência da cotação) |
| `dados_pessoais` | text, `encrypts` + `serialize coder: JSON` | `cpf`, `placa`/`chassi`, `cep_residencia`, `cep_pernoite`, `nome`, `nascimento`, `sexo`, `condutor_principal{cpf,nome,nascimento,sexo,parentesco}`, `email`, `telefone` |
| `veiculo` | jsonb, `null: false, default: {}` | `marca`, `modelo`, `ano_modelo`, `ano_fabricacao`, `fipe_code`, `fipe_preco`, `zero_km` (sem placa) |
| `condicoes` | jsonb, `null: false, default: {}` | `renovacao`, `insurer_code`, `classe_de_bonus`, `codigo_ci`, `under_24`, `leilao`, `inicio_vigencia` |
| `opcoes` | jsonb, `null: false, default: {}` | a forma achatada do R-P12: `{ peril => [{ slug, coverage_amount, deductible }] }` |
| `planos` | jsonb array, `null: false, default: []` | `{ chave, nome, selecao, precos, ajustes }` |
| `gravado` | jsonb, `null: false, default: {}` | `{ chave, selecao, gravacao (inteiro que sobe a cada PUT), gravado_em }` |
| `pdf` | jsonb, `null: false, default: {}` | `{ blob_id, gravacao }` do último PDF baixado |
| `proposta` | jsonb nula | `{ chave, plano, parcelas, gerada_em, link }` (sem dado pessoal) |
| `expira_em` | datetime | `expiration_date` da Justos |
| índices | `account_id`, `autonomia_agent_id`, `[conversation_id, id]`, `[conversation_id, chave_do_pedido]` | |

Métodos do model: `self.ultima_da_conversa(conversation_id, agent_id)`, `plano(chave)`, `vencida?(agora = Time.current)`,
`renovacao?`. Sem callbacks.

**Retorno ao modelo** (JSON, nunca dado pessoal nem comissão): `veiculo: { marca_modelo, ano_modelo }`,
`planos: [{ plano, nome, preco_anual, a_vista, parcelado: [...], coberturas: [rótulos] }]` (valores formatados com
`SeguroViagem::Dinheiro.brl`), `ajustes`, `plano_do_pdf`, `pdf_vai_junto`, `renovacao`, `condutor_jovem_no_preco`
(R-J7), `faltando` (só nomes de campo).

### T5 — Flag, catálogo, fornecedor e pasta do Justos (PR2)

**Arquivos**
- Modificar `config/features.yml` (flag `agente_seguro_auto_justos`, `enabled: true`, `column: feature_flags_ext_2`, posição 63 = `1 << 62`
  = 4611686018427387904, comentário no padrão das linhas 1530-1534, atualizar o comentário da 62 "sobra 0 na ext_2"),
  `app/javascript/dashboard/featureFlags.js` (`AGENTE_SEGURO_AUTO_JUSTOS`), `spec/models/concerns/featurable_positions_spec.rb`
  (nome no fim da lista da ext_2, linha 62), `spec/models/account_spec.rb` (bit da 63, linhas 390-393),
  `SVC/contratados.rb` (entrada do contrato comum e `Contratados.rodadas(agent)`), `app/services/autonomia/seguradoras/fornecedores.rb`
  (entrada `justos` e o leitor `comissao(fornecedor)` = `CATALOGO.fetch(f)[:comissao]`, R-P10),
  `app/services/autonomia/agents/rodadas_do_turno.rb` (R-P21: `Ajudantes.rodadas(agent) || FerramentasProntas.rodadas(agent) ||
  Contratados.rodadas(agent) || QuoteAgent::Builder.rodadas_do_turno(agent)`; `Contratados.rodadas` devolve
  `{ max_rodadas: modelo[:rodadas], max_segundos: Autonomia::FerramentasProntas::PRAZO_DAS_RODADAS, uma_escrita_por_turno: true }`
  só para contratado cujo modelo tem `rodadas`, senão nil),
  `config/locales/autonomia_contratados_liberados.{en,pt_BR}.yml` (`modelos.seguro_auto_justos.title: Seguro Auto Justos`).
- Criar `SVC/contratados/seguro_auto_justos/instrucao.md` (provisório de uma linha: "Instrução em construção (T16)."),
  `SVC/contratados/seguro_auto_justos/base/.keep` (a base real vem no T17; pasta sem `.md` → `versao_de` de lista vazia,
  e a semeadura devolve `false` sem custo, `base.rb:89`). **Commitar só o `.keep`** (R-P4): o rascunho da base está não
  rastreado na mesma pasta.
- `app/services/autonomia/seguradoras/justos/codigos.rb` (só constantes: `ACESSO_RECUSADO`, `PEDIDO_INVALIDO`,
  `INDISPONIVEL`, `NAO_ENCONTRADO`, `VEICULO_MODIFICADO`, `TODOS`).

**Specs:** acrescentar em spec do catálogo: `seguro_auto_justos liberado só para seguros/corretora com a flag e o cofre,
sem exigir as prontas`; `disponivel? exige chave de IA da conta`; `Gratis.para_tela do Justos: 7 dias, 19700 BRL`;
`Fornecedores.comissao('justos')` = `{ faixa: 10..25, padrao: 10 }` e nil na Universal. Criar
`spec/services/autonomia/agents/rodadas_do_turno_contratado_spec.rb`: `contratado Justos: 3 rodadas e uma escrita por
turno`; `Bia (com prontas) continua com as rodadas das prontas`; `agente comum e Lia: mesmo retorno de antes` (R-P21).
Rodar `pnpm i18n:fork:check` (R-P32).
**Guardas B3:** `featurable_positions_spec`, `account_spec` (bit). **Pronto quando:** a flag está na posição 63 nos 4
lugares; `ruby -c`/rubocop limpos.

### T6 — Cliente HTTP da Justos (PR2)

**Arquivos**
- Criar `JUS/cliente.rb`, `JUS/conferencia.rb` (registrada no `Fornecedores` pelo T5 por nome de classe).
- Copiar as fixtures para `spec/fixtures/files/justos/*.json` **anonimizando** (R-P5): `cotacao_v2.json` e
  `put_coverages_annual.json` trazem em `user.name`/`user.surname` o nome real de uma pessoa (repo
  PÚBLICO) → `JOANA`/`EXEMPLO`, `user.gender` → `F`. Conferir arquivo por arquivo que não sobra CPF, nome, e-mail,
  telefone, placa ou chassi reais (`pessoa_cpf.json` traz `Joana Exemplo`/`12345678909`, `checkout_link.json` traz
  `exemplo.invalid`, `veiculo_placa.json` traz `ABC1D23` e o chassi de exemplo público `9BWZZZ377VT004251`). O relatório
  lista cada troca. As originais em `.superpowers/` não são commitadas.
- Modificar `.env.example` (bloco "Agente contratado Seguro Auto Justos" com as 4 variáveis comentadas e sem valor).
- Specs: `spec/services/autonomia/seguradoras/justos/cliente_spec.rb`, `spec/services/autonomia/seguradoras/justos/conferencia_spec.rb`.

**Assinaturas (`Justos::Cliente`)**
```ruby
class Erro < StandardError; attr_reader :codigo, :mensagem_da_seguradora; end   # como Universal::Cliente::Erro
def self.do_acesso(acesso)         # lê as colunas pelo mapa de Fornecedores.campos('justos') (login -> broker_id, senha -> cnpj) e passa account_id (R-P13)
def initialize(account_id: nil, broker_id:, cnpj:, leitura: LEITURA)  # sem account_id, sem cache do Bearer
def entrar(cache: true)            # -> bearer (String); cache 50 min só com account_id e cache: true; nunca em log
def veiculo_por_placa(placa)       # GET /brokers/vehicle/plate/{placa}  -> Hash slice (manufacturing_year, model_year, brand, model, fipes_info[{fipe_code, description, fipe_price}])
def veiculo_por_chassi(chassi)     # GET /brokers/vehicle/chassis/{chassi}
def pessoa(cpf)                    # GET /brokers/user/personal-information/{cpf} -> { 'nome', 'nascimento' (Date|nil), 'sexo' } ; 404 -> NAO_ENCONTRADO
def seguradoras                    # GET /brokers/insurer -> [{ 'codigo', 'nome' }], cache 1 dia (chave sem credencial)
def cotar(corpo)                   # POST /brokers/quote -> { 'quote_id', 'opcoes' (forma achatada do R-P12), 'plans' => [{ 'name', 'coverages_selected' }], 'expiration_date' }
def precificar(quote_id, selecao)  # POST /brokers/quote/{id}/pricing -> só { 'total', 'installments' => [{ 'months', 'amount', 'total_amount' }] } de 'annual' (R-P11; quem chama aplica Precos.de, T9)
def gravar_anual(quote_id, selecao)# PUT /brokers/quote/{id}/coverages { coverages_selected, policy_type: 'annual' }; confere policy_type == 'annual' na resposta, senão Erro(INDISPONIVEL)
def pdf_da_cotacao(quote_id)       # GET JUSTOS_PDF_COTACAO_URL?id= -> bytes; exige "%PDF-" no início e <= 10 MB, senão Erro(INDISPONIVEL)
def propor(corpo)                  # POST /brokers/quote/convert-formal-quote; exige corpo['policy_type'] == 'annual' e installments inteiro (senão ArgumentError antes da chamada)
def link_do_app(quote_id)          # GET /brokers/quote/{id}/checkout-link -> app_download_url (só https)
```
- Token do parceiro: `GET #{JUSTOS_TOKEN_URL}?iss=#{JUSTOS_ISS}` → `{token}`; login `POST /brokers/auth/api-token` JSON
  `{ token, brokerId, cpf_cnpj }` (CNPJ só dígitos). Cache do Bearer: `Rails.cache`, chave
  `"autonomia:justos:bearer:v1:#{account_id}:#{hmac(broker_id + cnpj)}"` (HMAC com `key_generator` domínio `justos/acesso`),
  `expires_in: 50.minutes`.
- 401/403 numa chamada com Bearer do cache: apaga o cache, entra de novo **uma vez** e repete a chamada (não é retry de
  rede: o 401 não processou nada). 401/403 no login → `ACESSO_RECUSADO`.
- Status: 2xx lido; 401/403 → `ACESSO_RECUSADO`; 404 em veículo/pessoa → `NAO_ENCONTRADO`; 450 → `VEICULO_MODIFICADO`;
  400/404/409/422 nas outras → `PEDIDO_INVALIDO` com `mensagem_da_seguradora` (≤ 200 caracteres, campo `message` ou `error`);
  resto → `INDISPONIVEL`. JSON inválido → `INDISPONIVEL`.
- Variável ausente → `Erro(INDISPONIVEL)` e log `[autonomia][justos] configuracao_ausente nome=<VAR>` (só o nome).
- Timeouts: `ABERTURA = 2`; `LEITURA = { token: 3, login: 4, veiculo: 10, pessoa: 10, seguradoras: 10, cotar: 20,
  precificar: 8, gravar: 10, pdf: 20, propor: 30, link: 10 }`; `max_retries = 0`. A conferência (dentro do request,
  limite 15 s) usa só token + login: pior caso 2+3+2+4 = 11 s.
- Log: uma linha por chamada `"[autonomia][justos] chamada=#{nome} status=#{status} ms=#{ms}"`. Nunca URL (leva placa
  e CPF no caminho), corpo, cabeçalho ou mensagem de exceção.
- `Justos::Conferencia.new(credenciais).call` (credenciais `{ 'broker_id', 'cnpj' }`, CNPJ só dígitos, 14 dígitos; senão
  `{ estado: 'nao_conferido', motivo: PEDIDO_INVALIDO }` sem chamada): `Cliente.new(account_id: nil, ...).entrar(cache: false)`
  (força login real; R-P13) →
  `{ estado: 'ok', motivo: nil, capacidades: {} }`; `ACESSO_RECUSADO` → `recusado`; outro → `nao_conferido` com o código.

**Specs (WebMock + fixtures; `around` troca `Rails.cache` por `MemoryStore`, B4)**
- `entrar: pede o token do parceiro com iss e faz login com brokerId e CNPJ só dígitos` (corpo exato).
- `entrar: guarda o Bearer 50 min por conta; segunda chamada não faz login`.
- `401 com Bearer do cache: entra de novo uma vez e repete` / `401 de novo: acesso_recusado` (não laça).
- `veiculo_por_placa devolve só os campos do slice` (sem `chassi`, `plate`).
- `pessoa converte nascimento dd/mm/aaaa para Date` / `404 → nao_encontrado`.
- `cotar devolve opcoes achatadas sem price nem price_breakdown e plans sem price/annual_price` (R2, R4, R-P12).
- `do_acesso lê broker_id do login e CNPJ da senha do acesso` (R-P13).
- `precificar não devolve commission_amount nem premium_amount` (R5).
- `gravar_anual manda policy_type annual` / `resposta sem annual → indisponível` (R1).
- `propor recusa corpo sem policy_type annual ou sem installments antes de chamar` (R1).
- `pdf_da_cotacao: bytes sem %PDF- → indisponível; > 10 MB → indisponível`.
- `450 → veiculo_modificado`; `ECONNRESET/timeout → indisponivel`; `JSON inválido → indisponivel`.
- `variável ausente → indisponivel sem chamada`.
- `log não leva URL, CPF, placa nem Bearer` (captura `Rails.logger.info` e confere que nenhuma linha contém os valores).
- Conferência: `login aceito → ok`, `401 → recusado/acesso_recusado`, `timeout → nao_conferido/indisponivel`,
  `CNPJ com 13 dígitos → nao_conferido/pedido_invalido sem chamada`.

**Guardas B3:** nenhuma. **Pronto quando:** sem `rescue StandardError`; rubocop limpo; `.env.example` sem valor real.

### T7 — Tabelas: cotação de auto e comissão (PR2)

**Arquivos**
- Criar `db/migrate/<ts>_create_autonomia_cotacoes_de_auto.rb` (colunas, defaults (R-P14) e índices do contrato comum; comentário no
  padrão de `20261125094247_create_autonomia_cotacoes_de_viagem.rb`), `db/migrate/<ts2>_add_comissao_percentual_to_autonomia_acessos_da_seguradora.rb`
  (`add_column :autonomia_acessos_da_seguradora, :comissao_percentual, :integer, limit: 2, null: true` — tabela pequena,
  add_column nulo sem default: sem reescrita nem trava longa).
- Criar `app/models/autonomia/agents/cotacao_de_auto.rb` (bloco de schema annotate, `encrypts :dados_pessoais` depois de
  `serialize :dados_pessoais, coder: JSON`, `validate :dados_exigem_cofre` como `acesso_da_seguradora.rb:74-79`).
- Modificar `db/schema.rb`, `app/services/autonomia/exclusao_da_conta.rb` (`['Autonomia::Agents::CotacaoDeAuto', :por_conta]`
  junto das linhas 140-141), `app/models/autonomia/agents/acesso_da_seguradora.rb` (validação
  `comissao_percentual` na `faixa` de `Fornecedores.comissao(seguradora)` quando presente; `comissao_efetiva` = coluna ou
  `padrao`; bloco annotate).
- Specs: criar `spec/db/autonomia_seguro_auto_tabelas_spec.rb`, `spec/models/autonomia/agents/cotacao_de_auto_spec.rb`;
  acrescentar no spec do model do acesso.

**Specs**
- tabelas: `dados_pessoais é text`; `toda FK tem índice` (`account_id`, `autonomia_agent_id`, `[conversation_id, id]`);
  `comissao_percentual existe e aceita nulo`.
- model: `dados pessoais saem cifrados no banco` (`enable_test_encryption!`; o valor cru da coluna não contém o CPF) (R4);
  `ultima_da_conversa só deste agente`; `vencida? pelo expira_em`.
- acesso: `comissão fora de 10..25 é inválida na Justos`; `nula vale o padrão 10`; `Universal sem comissão continua válida`.
- `spec/services/autonomia/exclusao_da_conta_spec.rb` passa (a tabela entra em `ETAPAS`).

**Guardas B3:** `exclusao_da_conta_spec`, Migration Version Check. **Pronto quando:** as duas versões são timestamps reais
e distintos; `db/schema.rb` com a versão maior.

### T8 — Acesso da corretora Justos e comissão (PR2) — depois de T2, T5, T6, T7

**Arquivos**
- Modificar `app/controllers/api/v1/accounts/autonomia/agents/acesso_da_seguradora_controller.rb` (`create` aceita
  `comissao_percentual` opcional; nova ação `update` só para a comissão), `config/routes.rb:742` (o `resource` segue
  `only: [:show, :create]`; ao lado, `patch 'acesso_da_seguradora', to: 'agents/acesso_da_seguradora#update'`, para não
  nascer PUT que o Guia listaria; R-P15),
  `app/models/autonomia/agents/acesso_da_seguradora.rb` (`payload_publico(administrador: false)` inclui
  `comissao_percentual: comissao_efetiva` só com `administrador: true` e só quando o fornecedor tem `comissao`;
  `SO_NA_TELA_DO_GUIA` ganha `'PATCH autonomia/agents/:agent_id/acesso_da_seguradora' => 'acesso_da_seguradora'`),
  `app/views/api/v1/accounts/autonomia/agents/_agent.json.jbuilder:40-42` (passa `administrador: Current.account_user&.administrator?`),
  `config/initializers/filter_parameter_logging.rb` (acrescentar só `broker_id`: `cnpj` já está, linha 37),
  `lib/sentry_http_auth_scrubber.rb` (acrescentar `broker_id` e `cnpj` à lista da linha 23),
  `config/locales/en.yml` + `pt_BR.yml` (`autonomia.contratados.recusa.{acesso_pendente,comissao_fora_da_faixa}`; o
  `render_recusa_do_contratado` lê `recusa.<motivo>`; R-P15).
- Specs: acrescentar no spec do controller do acesso e no request spec do agente.

**Passos**
1. `update` (PATCH): `somente_administrador` (recusa por `Contratar::Recusado`, como o resto do controller); sem acesso
   gravado → 422 `{ code: 'acesso_pendente', campo: 'comissao_percentual' }`;
   fora da faixa → 422 `{ code: 'comissao_fora_da_faixa', campo: 'comissao_percentual' }` (i18n `autonomia.contratados.recusa.*`);
   modelo sem `comissao` (Universal) → 422 `indisponivel`. Grava só a coluna. Não chama a Justos.
2. `create` da Justos: campos `broker_id`/`cnpj` (do `Fornecedores`), CNPJ normalizado só dígitos, mais
   `comissao_percentual` opcional validado antes de conferir (fora da faixa → 422 sem chamar a Justos).
3. `show` passa `administrador:`.

**Specs**
- `POST Justos: login real aceito grava broker_id e CNPJ cifrados e a comissão; resposta sem broker_id, CNPJ nem comissão para quem não é administrador` (R11).
- `POST Justos com comissão 30 → 422 sem chamar a Justos`.
- `PATCH comissão: administrador grava 15; agente com autonomia_manage sem ser administrador → 401 (:unauthorized)`
  (financeiro não se delega; mesmo status do POST de hoje, `acesso_da_seguradora_spec.rb:140`).
- `PUT no acesso não existe` (rota) (R-P15).
- `PATCH comissão sem acesso → acesso_pendente`; `PATCH no agente da Universal → indisponivel`.
- `GET por quem não é administrador não traz comissao_percentual`; `jbuilder do agente idem` (R5).
- `agente de outra conta → 404` (R10).

**Guardas B3:** `automacao/acoes_permitidas_spec` (o PATCH novo precisa estar classificado ou fora do catálogo; com
`SO_NA_TELA_DO_GUIA` ele fica fora), `formatos_spec` (se a CI acusar, regerar pelo artefato `guide-generated-N`),
`spec/lib/sentry_http_auth_scrubber_spec.rb`.
**Pronto quando:** sem rota de escrita da comissão alcançável pelo Guia; specs escritos.

### T9 — Peças puras: coberturas pedidas, planos e preços (PR2) — depois do T6 (fixtures)

**Arquivos**
- Criar `NAT/seguro_auto/coberturas_pedidas.rb`, `NAT/seguro_auto/planos_do_auto.rb`, `NAT/seguro_auto/precos.rb`,
  `NAT/seguro_auto/rotulos_do_auto.rb` (nomes únicos, R-P8; rótulo em português de cada peril/opção para o resumo ao modelo, a partir de
  `coverage_amount`/`deductible`/tabelas, nunca da `description` da cotação, que nasce mensal).
- Specs: um por arquivo em `spec/services/autonomia/agents/tools/native/seguro_auto/`.

**Assinaturas**
```ruby
CoberturasPedidas.aplicar(opcoes:, base:, pedidos:) # -> [selecao (Hash peril => slug|nil), ajustes (Array)]
PlanosDoAuto.prontos(cotacao_resposta)               # -> [{ 'chave', 'nome', 'selecao' }] dos plans[] (só name e coverages_selected)
PlanosDoAuto.resumo(planos, opcoes)                   # -> o que vai ao modelo (sem selecao crua)
Precos.de(annual)                                     # -> { 'total', 'a_vista', 'faixas', 'max_parcelas' } (entrada: o fatiado do R-P11)
RotulosDoAuto.da_selecao(selecao, opcoes)             # -> ['Danos materiais R$ 100 mil', ...]
```

**Specs (com `spec/fixtures/files/justos/*.json`)**
- coberturas: `300 mil de danos materiais vira 250 mil com ajuste dito` (exemplo 10, R2-aceite); `40 mil vira 50 mil`;
  `maximo de carro reserva vira 30 dias`; `franquia reduzida indisponível vira básica`; `vidros false tira a opção`;
  `roubo e furto e assistência 24h sempre presentes`; `resto segue a base (Completo)`; `opção que a cotação não tem:
  ajuste com usado nil`.
- planos: `três planos com as chaves roubo_e_furto, terceiros e completo`; `nunca lê price nem annual_price` (R2).
- preços (`pricing_completo.json`): `total 3454,08; à vista 3118,92; faixas 1, 2–4 (3286,92) e 5–10 (3454,08, parcela 345,41)`;
  `não expõe commission_amount` (R5); `parcela de 345,408 vira 345,41` (R-P16).
- coberturas: `franquia básica vira franquia-7.5 e majorada franquia-10` (R-P16).
- rótulos: `assistência descrita sem "1 por mês"` (não lê `description`).

**Guardas B3:** nenhuma. **Pronto quando:** funções sem IO e sem estado; rubocop limpo.

### T10 — Peças com IO: veículo, segurado, falhas, chaves e motivos (PR2) — depois de T6 e T7

**Arquivos**
- Criar `NAT/seguro_auto/veiculo_do_auto.rb` (`VeiculoDoAuto`), `NAT/seguro_auto/segurado.rb`,
  `NAT/seguro_auto/falhas_do_auto.rb` (`FalhasDoAuto`) (nomes únicos, R-P8), `NAT/seguro_auto/chaves.rb`,
  `NAT/seguro_auto/falta.rb` (`Falta = Struct.new(:codigo, :texto, :faltando, :extra, keyword_init: true)`, usada por T10
  e T12; R-P17), `app/services/autonomia/agents/tools/motivos_do_seguro_auto.rb`.
- Modificar `app/services/autonomia/agents/tools/recusa.rb:113` (`.merge(MotivosDoSeguroViagem::MOTIVOS).merge(MotivosDoSeguroAuto::MOTIVOS)`),
  `config/locales/en.yml` + `pt_BR.yml` (`autonomia.contratados.justos.notas.{acesso_recusado,indisponivel,proposta_recusada,proposta_ja_gerada,fora_do_perfil}`, ao lado de `universal:` em en.yml:1153 / pt_BR.yml:2248).
- Specs: um por classe em `spec/services/autonomia/agents/tools/native/seguro_auto/`.

**Assinaturas**
```ruby
VeiculoDoAuto.resolver(cliente:, placa:, chassi:, versao_fipe:, zero_km:, hoje:)
#  -> [veiculo_hash, nil] ou [nil, Falta(codigo, texto, faltando, extra)]
#  placa/chassi não achado (Cliente::Erro NAO_ENCONTRADO) -> Falta('veiculo_nao_encontrado') (R-P17).
#  barreiras no servidor: fipe_preco > 250_000 -> 'fora_do_perfil'; hoje.year - ano_fabricacao > 20 -> 'fora_do_perfil';
#  várias versões e versao_fipe nil/fora -> 'versao_fipe' com extra { versoes: [{ indice: 1, descricao: }] };
#  ano_modelo >= hoje.year e zero_km nil -> 'zero_km'. Código FIPE e ano SEMPRE da consulta (R3).
Segurado.montar(cliente:, cpf:, digitados: { 'nome', 'data_nascimento', 'sexo' }, cep:, hoje:)
#  -> [insured_hash (corpo v2), idade, nil] ou [nil, nil, Falta('dados_do_segurado', faltando: %w[data_nascimento ...])]
#  prioridade: o que a Justos achou; o digitado só preenche o que faltou. birth_date em aaaa-mm-dd. Nunca devolve valores.
#  CPF não achado (Cliente::Erro NAO_ENCONTRADO) = nada achado -> Falta('dados_do_segurado', faltando: %w[nome data_nascimento sexo])
#  (exemplo 8 do HTML; R-P17).
FalhasDoAuto.tratar(erro, acao:, agent:, conversation:)            # como SeguroViagem::Falhas.tratar, códigos da Justos
FalhasDoAuto.tratar_proposta(erro, acao:, agent:, conversation:)   # 4xx do convert -> 'proposta_recusada' + nota, sem pedir correção
Chaves.do_pedido(conversation_id:, corpo_canonico:)          # HMAC domínio 'seguro_auto/pedido'
Chaves.da_proposta(cotacao_id:, plano:, selecao:, parcelas:, email:, telefone:, inicio:, ci:) # HMAC domínio 'seguro_auto/proposta'
```
Motivos novos (frases no padrão de `motivos_do_seguro_viagem.rb`; **conferir com `git grep` que nenhum código já existe
em `Recusa::MOTIVOS`**, o `merge` sobrescreveria em silêncio): `cotacao_auto_sem_conversa`, `dados_da_cotacao_auto`,
`versao_fipe`, `zero_km`, `seguradora_anterior`, `dados_do_segurado`, `fora_do_perfil`, `veiculo_nao_encontrado`,
`veiculo_modificado`, `sem_cotacao_auto`, `plano_auto_inexistente`, `cotacao_auto_vencida`, `parcelas_invalidas`,
`falta_codigo_ci`, `resumo_nao_confirmado`, `proposta_ja_gerada`, `proposta_recusada`, `proposta_auto_em_andamento`.
Reusar como estão: `acesso_recusado`, `indisponivel`, `pedido_invalido`, `turno_superado`.

`FalhasDoAuto`: `acesso_recusado` marca o acesso `recusado` (`marcar_recusado`: `update!` com rescue só de
`ActiveRecord::ActiveRecordError`, exceção da C9, R-P18), nota e texto "passe para a equipe"; `indisponivel` → "tente uma
vez; se falhar, passe para a equipe"; `pedido_invalido` → mensagem da Justos rotulada `Recusa::AVISO_DE_DADO_EXTERNO`,
só ao modelo; `veiculo_modificado` → fora do perfil + nota + passar. Sem ramo `nao_encontrado`: veículo e CPF não achados
viram `Falta` nas próprias peças (R-P17). Nota por `Autonomia::Insurance::NotaNaHora.postar(..., chave: "justos:#{falha}:#{acao}:#{conversa}")`
(só lê a classe da Lia, não a altera).

**Specs**
- segurado: `CPF não achado (404): falta nome, data_nascimento e sexo, sem recusa de placa` (R-P17).
- veículo: `uma versão: segue com fipe_code da consulta`; `duas versões sem índice: recusa versao_fipe com a lista`;
  `índice 2: usa o fipe_code da 2ª`; `FIPE 260 mil: fora_do_perfil sem cotar` (R3); `fabricação há 21 anos: fora_do_perfil`;
  `ano atual sem zero_km: pergunta`; `placa não achada: veiculo_nao_encontrado`.
- segurado: `nome, nascimento e sexo da Justos vão ao corpo e nunca ao retorno` (R4); `nascimento convertido para aaaa-mm-dd` (aceite 11);
  `CPF sem nascimento: falta só data_nascimento`; `digitado preenche só o que faltou`.
- falhas: `acesso recusado marca o acesso e deixa uma nota por conversa`; `pedido inválido não vai à nota`.
- chaves: `mesmo dado em outra ordem de chaves = mesma chave`; `e-mail diferente = outra chave`; `chave não contém o CPF`.

**Guardas B3:** `recusa_registro_spec` (os gatilhos dos motivos novos entram junto das ferramentas, T12–T14; aqui só
`FalhasDoAuto.tratar`/`tratar_proposta`, no padrão das linhas 859-885 do spec; ids `falhas_do_auto.rb#<metodo>#N`),
`recusa_guarda_spec` (ids únicos, R-P8), `sem_texto_fixo_ao_cliente_spec` (a nota sai pela `NotaNaHora`, que **já** está
em `PONTOS`, linha 79: nenhum ponto novo). Texto pt novo com "ganh"/"perd" → `fora-do-pacote.json` e
`pnpm i18n:fork:check` (R-P32).
**Pronto quando:** nenhum valor pessoal no retorno; rubocop limpo.

### T11 — Gravação anual, PDF e cartão "antes da fala" (PR2) — depois de T6, T7

**Arquivos**
- Criar `NAT/seguro_auto/gravacao.rb`, `NAT/seguro_auto/entrega_da_cotacao.rb`,
  `app/services/autonomia/agents/operate/cartoes_antes_da_fala.rb`.
- Modificar `app/services/autonomia/agents/operate/cartoes_do_turno.rb` (só rejeitar os cartões `antes` na `marca`),
  `app/services/autonomia/agents/operate/responder.rb` (rota para a cadeia, meta, clássico), `app/jobs/autonomia/agents/operate/chunked_delivery_job.rb`
  (pedaço 0), `app/services/autonomia/agents/operate/telemetria_do_turno.rb` (evento `fala_degradada`),
  `app/jobs/autonomia/agents/tools/reap_stale_runs_job.rb` (método próprio do PDF da cotação de auto).
- Criar (correção 1) `app/jobs/autonomia/agents/operate/chunked_delivery_job/cartoes_antes_do_pedaco.rb` (o PDF e a espera
  do canal no pedaço 0).
- Specs: `spec/services/autonomia/agents/tools/native/seguro_auto/gravacao_spec.rb`,
  `.../seguro_auto/entrega_da_cotacao_spec.rb`, `spec/services/autonomia/agents/operate/cartoes_antes_da_fala_spec.rb`;
  acrescentar em `spec/services/autonomia/agents/tools/fluxo_assincrono_sem_texto_pronto_spec.rb` (o `contain_exactly`
  da linha 55 ganha `.../seguro_auto/entrega_da_cotacao.rb`, e um exemplo novo confere `content` `'nil'` e `attachments`
  `'[blob.signed_id]'`) e em `spec/services/autonomia/insurance/receita/sem_texto_fixo_ao_cliente_spec.rb` (`PONTOS`,
  linhas 58-62) (R-P19).

**Assinaturas** (revisadas na correção 1 do T11)
```ruby
Gravacao.gravar!(cliente:, cotacao:, chave_do_plano:, com_pdf:)
#  FORA de transação (quem chama também, R-P20): lê a linha (base = gravado['gravacao']); PUT anual com a selecao do plano;
#  com_pdf: GET do PDF e blob em duas fases (linha salva, depois o arquivo; nenhum arquivo sem linha) com
#  metadata EntregaDeArquivo.marca(run_id: nil, finalidade: EntregaDaCotacao::FINALIDADE). Depois, lock curto numa cópia
#  lida do banco (D4-31): se a gravação ainda é a base, gravado = { chave, selecao, gravacao: base+1, gravado_em } e
#  pdf = { blob_id, gravacao: base+1 } (ou {} quando não há PDF novo: o PDF de um plano anterior nunca vale; correção 2:
#  com com_pdf false e o MESMO plano da base, chave e selecao iguais e sem incerto, o pdf da base com a gravação nova).
#  Numa transação (joinable) levanta ArgumentError antes da rede. Erro de banco na linha do blob sobe (C9).
#  Conflito (a gravação mudou): gravado = { gravacao: atual+1, incerto: true }, pdf = {}, o PDF baixado vai para a
#  limpeza e sobe Justos::Cliente::Erro(INDISPONIVEL); QueryCanceled/LockWaitTimeout no lock curto: o mesmo.
#  -> { cotacao:, gravado: true, pdf: true|false (a cópia tem PDF da gravação nova) }. Erro do cliente no PUT sobe (quem chama trata em Falhas); erro no PDF
#  (download, armazenamento, linha do blob): pdf false, log pelo método local de rastreio (não é recusa, R-P9), a venda
#  segue (R7).
EntregaDaCotacao.cartao(cotacao)  # { 'tipo' => 'cotacao_auto', 'chave' => "#{cotacao.id}:#{cotacao.pdf['gravacao']}", 'rich_message' => nil, 'posicao' => 'antes' }
EntregaDaCotacao.cartao?(cartao); EntregaDaCotacao.cotacao_do(cartao, conversation)
EntregaDaCotacao#postar!          # como EntregaDoComparativo: o MessageBuilder fica em #criar, com content: nil e o literal attachments: [blob.signed_id];
                                  # private com responsável; grava CHAVE = 'autonomia_cotacao_auto',
                                  # CHAVE_DO_BLOB = 'autonomia_cotacao_auto_blob' (correção 3) e
                                  # CHAVE_DA_GRAVACAO = 'autonomia_cotacao_auto_gravacao' (R-P19)
EntregaDaCotacao.motivo_para_nao_postar(cartao, conversation) # 'cotacao_sumiu' | 'plano_mudou' (sai só se cotacao.gravado['gravacao'] == cotacao.pdf['gravacao'] == a do cartão) | 'pdf_sumiu'
EntregaDaCotacao.saiu?(cotacao)   # o PDF guardado, válido para a gravação atual, está na conversa (postado e não falhou)?
                                  # Reconhece pelo BLOB (CHAVE_DO_BLOB), não pela gravação (correção 3): o mesmo plano
                                  # regravado sem PDF novo mantém o blob e segue true; outro plano com PDF novo, false.
                                  # Contrato com T12/T13/T14: PDF guardado da gravação atual e !saiu? -> marcar o cartão
                                  # de novo no turno; saiu? true -> não marca
```
**Cartão antes da fala** (`CartoesAntesDaFala`, só para cartões com `'posicao' => 'antes'`; os de hoje não têm a chave e
não mudam):
1. `CartoesAntesDaFala.antes(delivery)`/`antes?(cartao)` separam os `antes` (com o mesmo `CartoesDoTurno.token`);
   `CartoesDoTurno.marca(delivery)` só rejeita os `antes` chamando `CartoesAntesDaFala.antes?` (C12).
2. **Ordem pelo canal (correção 1, R-T11-1):** `Responder#deliver` manda o turno com cartão `antes` sempre para a cadeia de
   pedaços (com ou sem humanização, sem voz: o áudio também vai com espera de 2 s). As referências (tipo, chave, token)
   vão no meta da cadeia (`CartoesAntesDaFala.no_meta`, chave `autonomia_cartoes_antes`). No pedaço 0
   (`ChunkedDeliveryJob::CartoesAntesDoPedaco`), depois das guardas: sob o lock da conversa, com `motivo_da_parada` de
   novo, `CartoesAntesDaFala.postar!` (pula se `postada?`, descarta com `cartao_descartado` se `motivo_para_nao_postar`);
   depois `CartoesAntesDaFala.saida`: `:esperar` reagenda o pedaço 0 em `ESPERA` com `autonomia_cartoes_antes_postados`
   (renovando "digitando", a marca do turno e a da fala); `:pode` posta o pedaço; `:anterior_falhou`/`:anterior_pendente`
   (TETO) registra `fala_degradada` e posta. A cadeia que para antes do PDF descarta o cartão; a que para depois dele, ou
   o turno refeito pelo dono novo, não.
3. Fora da cadeia (`ResponderAPassagem`, `ResponderAoEvento`, `ResponderAoEventoDaViagem`, resposta sem pedaço; correção
   2): `Responder#pdf_antes_no_canal`, no começo do `classic_deliver`, posta o PDF sob o lock com `parada_na_hora_de_postar`
   e espera no turno (`CartoesAntesDaFala.esperar_no_turno`: lê `saida` a cada `PAUSA_NO_TURNO` = 1 s, até o
   `TETO_NO_TURNO` = 20 s, próprio, abaixo do desligamento do Sidekiq, com `ConexaoDoBanco.soltar` antes de cada pausa;
   a cadeia segue com o TETO de 60 s; degradação em `fala_degradada`, correção 3); o texto sai depois, sob o lock e com
   as guardas de novo, pelo `post_reply!` de cada classe (chave da passagem, marca do evento). Sem cartão `antes`,
   `pdf_antes_no_canal` devolve nil sem consulta. Limite aceito (correção 3): o turno de evento não reconhece turno
   superado; o texto do evento pode sair depois do texto de um turno novo do cliente (a espera alarga essa janela).
4. Erro ao postar: savepoint por cartão, log com ids e classe + `cartao_nao_enviado` motivo=erro_ao_postar, e a resposta
   segue (rescue só de `ActiveRecord::ActiveRecordError`). **Zero mudança fora do Justos (ledger, R-P3):** sem cartão
   `antes`, nem o Responder nem o job consultam nada novo; meta e pedaços saem iguais.
5. `ReapStaleRunsJob`: o PDF da cotação de auto sem mensagem, com 30 min, num método próprio
   (`EntregaDaCotacao.blobs_sem_mensagem`); o do voucher da Bia fica como era (C14, construção aditiva; correção 2).

**Specs**
- gravação: `PUT sempre com policy_type annual antes do PDF` (ordem das requisições no WebMock) (R1, aceite 8);
  `gravacao sobe a cada PUT`; `PDF falhou: pdf false e gravado true`; `PDF guardado é o do plano recém-gravado` (R7).
  Correção 1: `a rede fica fora de transação`; `gravação sem PDF novo esvazia o PDF anterior`; `conflito: nada vale, PDF
  apagado, indisponível`; `lock curto que não veio: indisponível`; `subida falhou: linha para a limpeza`.
- entrega: `cartão com gravacao antiga não posta (plano_mudou)` (R7); `outro plano gravado sem PDF novo: plano_mudou`;
  `.saiu?` (correção 3: `mesmo plano regravado sem PDF novo (o blob fica): true`; `outro plano gravado com PDF novo
  (outro blob): false`); `anexo sem texto; nota privada com responsável`.
- antes da fala (pelo estado do canal e da fila, não pelo id): `pedaço 0 se reagenda em ESPERA enquanto o PDF não tem
  source_id`; `sai no job seguinte ao source_id`; `TETO: sai degradado`; `PDF falhou: sai degradado`; `turno descartado:
  nenhum PDF`; `turno mudou na espera: PDF já saído não vira descarte`; `cartão sem posicao (comparativo da Bia) continua
  depois da âncora` (R9); `falha ao postar o PDF não impede a resposta` (aceite 9); `Bia e agente comum: sem cartão
  antes, CartoesAntesDaFala não é chamado, meta e mensagens iguais` (ledger, R-P3).
- reaper: `blob da cotação de auto sem mensagem há 31 min é purgado; há 10 min fica`.
- correção 2: por classe (passagem, evento, evento da viagem), `o texto espera o PDF sair para o canal`; `PDF privado não
  segura`; `voz desligada no turno com cartão antes`; `gravação da proposta com o mesmo plano mantém o PDF`; `gravar! numa
  transação: ArgumentError`.

**Guardas B3:** `fluxo_assincrono_sem_texto_pronto_spec` (entrega só anexo), `sem_texto_fixo_ao_cliente_spec` (`PONTOS`:
`'app/services/autonomia/agents/tools/native/seguro_auto/entrega_da_cotacao.rb::Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao#criar'`
com `tipo: :anexo_sem_texto`; R-P19),
specs existentes de `CartoesDoTurno`/`ChunkedDeliveryJob`/`Responder` passam sem edição. **Pronto quando:** nenhum
spec da Bia editado; o revisor confirmou que nenhum cartão sem `posicao` mudou de caminho.

### T12 — Ferramenta `cotar_seguro_auto` (PR2) — depois de T8, T9, T10, T11

**Arquivos**
- Criar `NAT/cotar_seguro_auto.rb`, `NAT/seguro_auto/pedido_do_auto.rb` (`PedidoDoAuto`, nome único R-P8; lê e confere
  os parâmetros; devolve `Falta` do que falta, sem IO), `NAT/seguro_auto/cotacao.rb` (orquestra a chamada à Justos e
  grava `CotacaoDeAuto`, para a ferramenta ficar abaixo do teto).
- Modificar `SVC/tools/registry.rb` (`DO_CONTRATADO` + `CotarSeguroAuto`), `spec/services/autonomia/agents/tools/recusa_registro_spec.rb`
  (um gatilho por saída de recusa nova).
- Specs: `spec/services/autonomia/agents/tools/native/cotar_seguro_auto_spec.rb`, `.../seguro_auto/pedido_do_auto_spec.rb`.

**Classe** (`< Native::Base`, `class << self; include Native::PortaDoContratado`; `escreve? = true`; slug
`cotar_seguro_auto`; `args_registraveis` só nomes de campo sem dado pessoal: `%w[ja_tem_seguro versao_fipe zero_km fora_do_perfil]`).

**Parâmetros** (`params`):
`placa` (string), `chassi` (string) — um dos dois; `cpf` (string, obrigatório); `cep_pernoite` (string, obrigatório);
`cep_residencia` (string; sem ele vale o pernoite); `ja_tem_seguro` (boolean, obrigatório); `seguradora_anterior_codigo`
(integer, da lista que a ferramenta devolve); `classe_de_bonus` (integer 0–10, como está na apólice); `codigo_ci` (string);
`versao_fipe` (integer, índice da lista); `zero_km` (boolean, só quando perguntado); `alguem_menor_de_24_dirige`
(boolean, true só quando o cliente contou); `condutor_principal` (`{ cpf, parentesco: enum spouse|parent|child|sibling|employee|business_partner|other }`,
só quando outra pessoa dirige mais); `leilao` (boolean); `modificado` (boolean); `nome`, `data_nascimento` (AAAA-MM-DD),
`sexo` (`M`|`F`) — só quando a ferramenta pediu; `coberturas` (objeto da tabela do contrato comum); `email`, `telefone`,
`inicio_vigencia` (AAAA-MM-DD) — opcionais, guardados para a proposta (não perguntar de novo); `fora_do_perfil` (enum
`aplicativo`|`taxi`|`eletrico`|`blindado`|`gnv`|`pep`, só quando o cliente contou; R-P24).

**Fluxo de `call`** (cada recusa por `recusar(codigo, texto, faltando:)`):
1. sem conversa → `error('cotacao_auto_sem_conversa')`.
2. `PedidoDoAuto#conferir` (sem IO), **nesta ordem**: `fora_do_perfil` presente ou `modificado: true` → `fora_do_perfil`
   + nota "fora do perfil Justos: <motivo>" + texto de passar, sem chamar a Justos (exemplo 6; R-P24); depois placa ou
   chassi; CPF com 11 dígitos; CEP com 8; booleanos `[true, 'true']`. Falta → `dados_da_cotacao_auto` com `faltando`.
   **Com placa ou chassi e outro dado faltando** (R-P25, exemplos 3 e 4): passa pelo passo 3 e roda
   `VeiculoDoAuto.resolver` antes de recusar; a recusa leva também `veiculo: { marca_modelo, ano_modelo }`, ou já sai
   como `versao_fipe`/`zero_km`/`fora_do_perfil`/`veiculo_nao_encontrado`. Sem CPF não cota.
3. `turno_superado?` (cópia do método de `cotar_seguro_viagem.rb:129-136`) → `turno_superado`.
4. Idempotência: `CotacaoDeAuto.where(conversation:, agent:, chave_do_pedido:).where('expira_em > ?', agora).last`
   → com `gravado` preenchido, devolve o resumo guardado com `pdf_vai_junto: false` e `ja_enviado: true`, sem chamar a
   Justos (aceite 11, R6); com `gravado` vazio (o PUT falhou na vez anterior), roda só o passo 10 (`Gravacao.gravar!`)
   nela, sem cotar de novo (R-P23).
5. Renovação = `ja_tem_seguro && (classe_de_bonus || seguradora_anterior_codigo)`; então exige os dois: código fora de
   `cliente.seguradoras` → `seguradora_anterior` com `extra: { seguradoras: [{ codigo, nome }] }`. `ja_tem_seguro` sem
   dado da apólice → cota como seguro novo (`is_insured: false`, `previous_bonus: "0"`) e devolve
   `aviso_renovacao: 'cotado como seguro novo; com a apólice entra o bônus'`.
6. `VeiculoDoAuto.resolver` → `Segurado.montar` (do segurado e, se houver, do condutor principal → `main_driver`).
7. `under_24` = idade do segurado < 24 ∨ idade do condutor principal < 24 ∨ `alguem_menor_de_24_dirige` (ruling do ledger + R-J6).
8. Corpo v2 exatamente como `chamadas-testadas.md` passo 5, com `broker_commission_percentage: acesso.comissao_efetiva`,
   `vehicle_use: 'personal'`, `car_modifications: false`, `is_auction: leilao == true`, `previous_bonus` em string.
9. `cliente.cotar` → `PlanosDoAuto.prontos`; com `coberturas` → `CoberturasPedidas.aplicar(base: completo)` = plano
   `personalizado`. Preços dos planos em paralelo (`Concurrent::Promises.zip(*futuros).value!`, um `Cliente#precificar`
   por plano, `Precos.de` em cada resultado; erro em qualquer um → `FalhasDoAuto.tratar`). R-P22: `cliente.entrar` antes
   de criar os futuros; cada futuro só faz HTTP (sem ActiveRecord nem `Rails.cache`) dentro de
   `Rails.application.executor.wrap`; o `.value!` roda dentro de
   `ActiveSupport::Dependencies.interlock.permit_concurrent_loads`.
10. Grava `CotacaoDeAuto` (create) e `Gravacao.gravar!(chave_do_plano: personalizado || 'completo', com_pdf: true)`;
    com `pdf: true` → `delivery.trocar_cartao(EntregaDaCotacao.cartao(cotacao))`.
11. Retorno JSON do contrato comum. `Justos::Cliente::Erro` → `FalhasDoAuto.tratar`. O cliente sai de
    `Justos::Cliente.do_acesso(agent.acesso_da_seguradora)` (R-P13). 4xx da cotação (`PEDIDO_INVALIDO`) volta ao modelo
    com a mensagem da Justos rotulada, sem nota (R-P26; a instrução decide entre pedir o dado e passar para a equipe).

**Specs (WebMock + fixtures; `enable_test_encryption!`; `MemoryStore`)**
- `cliente que manda tudo: uma cotação, três preços, grava o Completo anual, PDF marcado como cartão antes` (exemplo 1).
- `ordem das chamadas: login, placa, CPF, quote, pricing×3, PUT annual, PDF` e `PUT antes do PDF` (R1, R7).
- `preço devolvido é o da simulação, não annual_price` (3454,08 e não 3631,32) (R2).
- `corpo da cotação: vehicle_fipe_code da consulta, birth_date aaaa-mm-dd, broker_commission_percentage da comissão do acesso` (R3, R5, aceite 11).
- `retorno não contém nome, nascimento, sexo, CPF, placa, comissão` (varre o JSON pelos valores das fixtures) (R4, R5, aceite 13).
- `coberturas pedidas: 4º plano personalizado gravado e PDF dele; ajuste "300 mil → 250 mil" no retorno` (exemplo 10).
- `segurado de 22 anos: under_24 true no corpo e condutor_jovem_no_preco true`; `41 anos e ninguém contou: false` (aceite 4).
- `renovação com seguradora, bônus: is_insured true, insurer_code e previous_bonus no corpo`; `ja_tem_seguro sem apólice: cota como novo com aviso` (aceite 14).
- `seguradora inválida: recusa seguradora_anterior com a lista`; `duas versões FIPE: recusa versao_fipe com a lista`.
- `mesmo pedido de novo: nenhuma chamada nova à Justos` (R6).
- `PDF 500: retorno com pdf_vai_junto false e planos` (R7, aceite 9).
- `acesso recusado: nota, acesso marcado, texto de passar` (R10); `turno superado: não cota`.
- `agente comum com o slug gravado não recebe a ferramenta` e `contratado de outra conta/sem acesso ok não recebe` (porta) (R10).
- `fora_do_perfil aplicativo: recusa fora_do_perfil com nota, sem chamar a Justos, mesmo sem CPF` (exemplo 6, R-P24).
- `só placa: recusa dados_da_cotacao_auto com faltando cpf/cep/ja_tem_seguro e veiculo marca_modelo/ano` (exemplo 3, R-P25).
- `repetição depois do PUT que falhou: grava e baixa o PDF sem nova cotação` (R-P23).
- `cotação 422 da Justos: retorno com a mensagem marcada como dado externo e sem nota` (exemplo 9, variante da cotação, R-P26).

**Guardas B3:** `recusa_registro_spec`, `base_escreve_declarado_spec`. **Pronto quando:** classe ≤ teto; specs escritos.

### T13 — Ferramentas `simular_seguro_auto` e `escolher_plano_seguro_auto` (PR2) — depois do T12

**Arquivos**
- Criar `NAT/simular_seguro_auto.rb`, `NAT/escolher_plano_seguro_auto.rb`.
- Modificar `SVC/tools/registry.rb`, `spec/services/autonomia/agents/tools/recusa_registro_spec.rb`.
- Specs: `spec/services/autonomia/agents/tools/native/simular_seguro_auto_spec.rb`, `.../escolher_plano_seguro_auto_spec.rb`.

**`simular_seguro_auto`** — `escreve? = false` (só lê na Justos; repetível no turno: com as 3 rodadas do Justos vale a
`UmaEscritaPorTurno`, que só trava ferramenta que escreve; R-P21). Params:
`plano_base` (string, chave da última cotação), `coberturas` (objeto, obrigatório). Fluxo: última cotação do agente na
conversa (nenhuma → `sem_cotacao_auto`; vencida → `cotacao_auto_vencida`); `plano_base` inexistente →
`plano_auto_inexistente` com as chaves; `CoberturasPedidas.aplicar(base: plano.selecao)`; `cliente.precificar`;
guarda como `ajuste_N` em `planos` (sob o lock de uma cópia lida do banco, R-P20); devolve `{ plano: 'ajuste_N', nome, preco_anual, a_vista, parcelado,
coberturas, ajustes }`. Não grava na Justos, não marca PDF.

**`escolher_plano_seguro_auto`** — `escreve? = true`. Params: `plano` (string). Fluxo: cotação/plano como acima →
`Gravacao.gravar!(com_pdf: true)` → cartão antes da fala → `{ plano, nome, preco_anual, a_vista, parcelado, pdf_vai_junto }`.
Plano já gravado (`gravado['chave'] == plano`) e com cartão `cotacao_auto` da mesma gravação já marcado neste turno
(`delivery.cartoes`) → não grava de novo.

**Specs**
- simular: `carro reserva 30 dias no Completo: só pricing, nenhuma cotação nova` (exemplo 5); `não chama PUT nem PDF`;
  `duas simulações no mesmo turno rodam` ; `ajuste_N guardado e devolvido`; `preço do pricing` (R2).
- escolher: `troca para roubo_e_furto: PUT annual com a seleção dele e PDF dele, sem nova cotação` (exemplo 11, aceite 9, R7);
  `plano inexistente: recusa com as chaves`; `PDF falhou: pdf_vai_junto false`.

**Guardas B3:** `recusa_registro_spec`, `base_escreve_declarado_spec`. **Pronto quando:** specs escritos.

### T14 — Ferramenta `gerar_proposta_seguro_auto` (PR2) — depois do T13

**Arquivos**
- Criar `NAT/gerar_proposta_seguro_auto.rb`, `NAT/seguro_auto/proposta.rb` (nome sem colisão; monta o corpo do convert e confere
  telefone/e-mail/vigência; sem IO).
- Modificar `SVC/tools/registry.rb`, `spec/services/autonomia/agents/tools/recusa_registro_spec.rb`.
- Specs: `spec/services/autonomia/agents/tools/native/gerar_proposta_seguro_auto_spec.rb`, `.../seguro_auto/proposta_spec.rb`.

**Classe** — `escreve? = true`. Params: `plano` (string, obrigatório), `parcelas` (integer 1–10, obrigatório),
`email` (string; sem ele, o guardado na cotação), `telefone` (string; sem ele, o guardado ou o do contato da conversa),
`inicio_vigencia` (AAAA-MM-DD ou null = assim que pagar), `cliente_confirmou_resumo` (boolean, obrigatório).

**Fluxo**
1. `cliente_confirmou_resumo != true` → `resumo_nao_confirmado`.
2. Última cotação (nenhuma/vencida → recusa); plano inexistente → recusa; `parcelas` fora de `1..precos['max_parcelas']`
   → `parcelas_invalidas` com o máximo.
3. Telefone: dígitos (`delete('^0-9')`); 12–13 dígitos começando com `55` → tira o `55` (lição D2-14); fora de 10–11 →
   `dados_da_cotacao_auto` faltando `telefone`. E-mail sem `@` ou com espaço → faltando `email`. Vigência no passado →
   faltando `inicio_vigencia`.
4. Renovação sem `codigo_ci` guardado → `falta_codigo_ci` ("peça a apólice").
5. `chave = Chaves.da_proposta(...)`. Proposta guardada com a mesma chave → devolve a guardada (se `link` nil, só
   `link_do_app`). Proposta guardada com **outra** chave → `proposta_ja_gerada` + nota à equipe ("a Justos não cancela
   proposta pela API"), sem segundo convert (R6, plano 5 "Ajustes").
6. **Primeiro, fora de qualquer transação** (T11 correção 2, R-P20; `gravar!` levanta `ArgumentError` dentro de uma):
   `gravado = Gravacao.gravar!(com_pdf: false)` com o plano escolhido (**PUT anual sempre antes do convert**, R1/R7).
   Com o mesmo plano já gravado (chave e selecao), o PDF guardado segue valendo com a gravação nova (`pdf: true`): trocar
   o cartão por `EntregaDaCotacao.cartao(gravado[:cotacao])` só se `EntregaDaCotacao.saiu?` for false (o PDF já entregue
   na escolha é o mesmo blob, então `saiu?` é true e o cartão não volta; T11 correção 3). **Depois**, sob o
   lock de uma cópia lida do banco (`CotacaoDeAuto.find(cotacao.id).with_lock`, D4-31; espera de lock →
   `proposta_auto_em_andamento`, como `ESPERA_DO_LOCK` da Bia, `gerar_proposta_seguro_viagem.rb:66`): relê a proposta;
   confere `travada.gravado['gravacao'] == gravado[:cotacao].gravado['gravacao']` (outra gravação entrou entre o PUT e o
   lock → `Justos::Cliente::Erro(INDISPONIVEL)` por `FalhasDoAuto.tratar`, sem convert);
   `cliente.propor({ 'quote_uuid' => quote_id, 'email' => ..., 'given_phone_number' => ..., 'policy_type' => 'annual', 'installments' => parcelas, 'scheduling_date' => inicio, 'ci_code' => ci })`
   (sem `ci_code` fora da renovação); grava `proposta` (sem link) **antes** de pedir o link; `cliente.link_do_app` e grava o link.
7. 4xx no convert → `FalhasDoAuto.tratar_proposta` (`proposta_recusada`, nota com o código, passar); erro de rede →
   `FalhasDoAuto.tratar`.
8. Retorno com espaço (`JSON_COM_ESPACO` de `gerar_proposta_seguro_viagem.rb:71`): `{ link_do_app, plano, parcelas,
   total, avisos: %w[email_da_justos app_com_telemetria vistoria_72h rastreador teste_80km] }` (o `total` é o da faixa
   das parcelas). O botão sai pelo caminho da Bia: o host `https://justos.app.link` está na instrução
   (`Interacao::Enderecos.do_dono`, `interacao/enderecos.rb:27-31`).

**Specs**
- `à vista: PUT annual, convert com policy_type annual e installments 1, link do app` (R1, aceite 7).
- `10x: installments 10 e total da faixa 5–10` (R2).
- `chamada idêntica: nenhum segundo convert` (R6); `e-mail diferente depois da proposta: proposta_ja_gerada + nota, sem convert` (R6).
- `convert ok e link falhou: proposta guardada; a repetição só pede o link` (R6).
- `renovação: ci_code no corpo; sem ci: falta_codigo_ci`; `seguro novo: corpo sem ci_code` (aceite 14).
- `telefone +55 31 99999-0000 vira 31999990000`.
- `resumo não confirmado: nada vai à Justos`.
- `retorno sem e-mail, telefone, nome ou comissão` (R4, R5); `link no JSON separado por espaço`.
- `convert 422: proposta_recusada com nota, sem pedir para corrigir dado` (exemplo 9).

**Guardas B3:** `recusa_registro_spec`, `base_escreve_declarado_spec`. **Pronto quando:** specs escritos; caminho do
dinheiro revisado por opus.

### T15 — Releitura da apólice anexada antes (PR2) — depois do T5 e do T7 (consulta `CotacaoDeAuto`, R-P27)

**Arquivos**
- Criar `SVC/contratados/anexos_anteriores.rb`.
- Modificar `app/services/autonomia/agents/operate/responder.rb#media` (`responder.rb:760-766`): depois do `extract`,
  `Contratados::AnexosAnteriores.completar(resultado, agent: @agent, delivery: delivery)` **só quando**
  `Contratados.modelo(@agent)&.dig(:rele_anexos)`; senão o resultado como está (Bia e todos os outros: zero mudança).
- Spec: `spec/services/autonomia/agents/contratados/anexos_anteriores_spec.rb`; acrescentar no spec do Responder um exemplo
  de "agente sem rele_anexos não lê anexo anterior".

**Desenho** (cópia do mecanismo de `SVC/specialists/materia.rb:145-179`, em arquivo próprio; a Lia não é tocada):
- PDFs anteriores do cliente (mensagens `incoming` públicas, antes de `delivery.origin_message_id`), janela de 32 anexos,
  até 3 legíveis em até 6 extrações, sem repetir o checksum já lido no turno, cada um com `enviado_em` (dd/mm/aaaa no
  fuso da conta), via `Operate::MessageMedia.new(attachments:, agent:).documents(limit:, attempts:)`.
- Fotos anteriores (até 2, só `file_type == 'image'`) **só enquanto não existe `CotacaoDeAuto` deste agente na
  conversa** (depois da cotação, o que a apólice trouxe está no estado): `MessageMedia.new(attachments: so_imagens).extract.images`.
- `completar` devolve um `MessageMedia::Result` novo (o `EMPTY` é congelado; nada é mutado); `transcripts` passam como
  vieram (a resposta por voz depende só do áudio deste turno).
- Mesmo desligamento de mídia (`Config.operate_media_enabled?`). Rescue só de `ActiveRecord::ActiveRecordError`,
  `ActiveStorage::FileNotFoundError`, `ActiveStorage::IntegrityError` → resultado do turno como veio + log com a classe.

**Specs**
- `PDF da apólice mandado 3 mensagens antes entra com enviado_em` (aceite 12).
- `mesmo PDF já lido no turno não entra duas vezes`; `PDF escaneado não ocupa vaga`.
- `foto anterior entra antes da cotação e não entra depois`.
- `agente da Universal (sem rele_anexos): nenhum anexo anterior` (R9).
- `operate_media desligado: nada`.

**Guardas B3:** nenhuma. **Pronto quando:** `responder.rb` com uma única linha nova de chamada (+ método de 3 linhas).

### T16 — Instrução `contratados/seguro_auto_justos/instrucao.md` (PR2) — redigir cedo; **a aprovação do Rodrigo vai no pedido de merge** (R-P2; não espera para implementar)

**Arquivos:** substituir `SVC/contratados/seguro_auto_justos/instrucao.md`; criar
`spec/services/autonomia/agents/contratados/instrucao_seguro_auto_justos_spec.rb`.

**Conteúdo** (direciona sem molde; marcadores `$nomeAgente`, `$nomeCorretora`, `$sobreCorretora` cercado como dado,
`$dataDeHoje`; exemplos só curtos e marcados "varie"; toda resposta devolve ao próximo passo):
1. Quem é (agente da `$nomeCorretora`, vende só o Seguro Auto Justos **anual**; mensal não existe aqui — se pedirem, diz
   que o anual tem ~10% à vista e segue). Trata o cliente pelo nome do contato do WhatsApp; **nunca** diz nome, data de
   nascimento ou sexo achados pelo CPF.
2. Mínimo para cotar: CPF, CEP de pernoite, placa ou chassi + "já tem seguro hoje?" (única pergunta obrigatória). Cotar
   sem pedir licença, sem recibo dos dados, sem perguntar garagem/rastreador/quilometragem/estado civil. Usa tudo o que
   o cliente mandou (e-mail, vigência, quem dirige) e repassa à ferramenta. Nunca pergunta "menos de 24 anos".
3. Apólice: oferece ler (foto ou PDF); PDF escaneado → pede foto da 1ª página. Da apólice repassa seguradora (escolhendo
   o código da lista que a ferramenta devolver), classe de bônus como está escrita e código CI. Sem apólice → cota como
   novo e avisa uma vez do bônus.
4. Versões FIPE: mostra a lista curta e repassa o número escolhido. 0 km: pergunta só quando a ferramenta pedir.
5. Apresentação da cotação: o PDF vai junto quando `pdf_vai_junto` (nunca dizer que mandou se for false); três opções
   com preço anual e à vista do retorno, "até 10x"; nunca calcula preço; ajustes ditos numa frase (exemplo 10).
6. Ajustes: "quanto fica com…" → `simular_seguro_auto`; "quero esse" (ver outro plano) → `escolher_plano_seguro_auto`
   (PDF do plano). Para fechar, `gerar_proposta_seguro_auto` direto com o plano (ela grava); não chamar `escolher` antes
   no mesmo turno (R-P21). Cliente que conta uso por aplicativo/táxi, carro elétrico, blindado, GNV ou que é PEP →
   `cotar_seguro_auto` com `fora_do_perfil` (a ferramenta deixa a nota) e passa para a equipe (R-P24).
7. Proposta: pergunta só o que falta (parcelas entre as faixas, e-mail, vigência); resumo com as declarações (uso
   particular, sem leilão, sem modificação, quem mais dirige e a frase de condutor jovem conforme `condutor_jovem_no_preco`);
   `gerar_proposta_seguro_auto` só depois do "pode" (`cliente_confirmou_resumo: true`); depois o botão e os avisos (e-mail
   da Justos, app com telemetria e localização, vistoria em 72 h exceto 0 km, rastreador em até 7 dias quando pedido,
   teste de 80 km com nota 70 em 24 dias; renovação confirmada dispensa o teste). Pagamento só no app, nunca dados de cartão.
8. Regras do produto (seção 4 do HTML): fora do perfil (aplicativo, táxi, elétrico, blindado, GNV, PEP, FIPE > 250 mil,
   > 20 anos, modificado) → uma frase e passa para a equipe com nota; leilão → limite de 70% da FIPE; desconto por
   direção só no mensal (anual = pontos e vouchers); assistência 24h = 12 acionamentos/ano (da base, não da cotação);
   cancelamento e correção depois da proposta → equipe; sem SAC (manda para o app).
9. Falhas: o que fazer com cada texto de ferramenta (tente uma vez/passe para a equipe); mensagem da Justos marcada
   como dado externo na cotação: dado errado → pede ao cliente; recusa ou apólice ativa na Justos → passa para a equipe
   (R-P26); só promete as 4 ferramentas.
10. Links: só `https://justos.app.link` (do retorno da proposta) e os oficiais da base; nunca link de busca.

**Specs**
- `só cita ferramentas que existem no catálogo do modelo` (toda palavra do texto, por `split` e sem a pontuação das
  pontas por `delete`, que `end_with?('_seguro_auto')` ∈ `ferramentas_nativas`; sem regex, R-P28).
- `contém o host https://justos.app.link` (botão, R-J11).
- `renderizada com os maiores valores cabe em MAX_INSTRUCTION_LENGTH` (cópia de `instrucao_spec.rb:54-60`).
- `não tem marcador sobrando depois de renderizar`.

**Guardas B3:** nenhuma. **Pronto quando:** revisor especialista de vendas leu (receita, Papéis); o texto vai para a
aprovação do Rodrigo no pedido de merge (R-P2).

### T17 — Base oficial do Justos (PR2) — **OK de gasto do Rodrigo vai no pedido de merge** (R-P2; receita "Onde parar")

**Arquivos:** os três `SVC/contratados/seguro_auto_justos/base/{condicoes_gerais,como_funciona,material_de_venda}.md`
**já existem como rascunho não rastreado** (91/23/13 blocos; relatório em `.superpowers/sdd/justos/base-report.md`):
revisar contra as fontes e commitar (R-P29); apagar o `.keep`; criar
`spec/services/autonomia/agents/contratados/base_seguro_auto_justos_spec.rb`.

**Fontes**
- `condicoes_gerais.md`: texto da CG anual v4 (agosto/2026, SUSEP 15414.629101/2025-39), PDF em
  `.superpowers/sdd/justos/oficial/cg-anual-v4-ago2026.pdf` (cópia estável; extrair com `pdftotext -layout`). Um bloco
  `###` por cláusula; o trecho ambíguo da assistência 24h ("um por mês"/"uma vez por vigência") fica **fora** (seção 8
  do HTML).
- `como_funciona.md`: FAQ oficial em `.superpowers/sdd/justos/oficial/faq/p1.json` e `p2.json` (155 artigos): app,
  telemetria, pontos e vouchers, pagamento, Pix Automático (não vale em renovação nem em apólice agendada; **sem** a
  restrição "só para quem tem 1 carro", que só a Legismap afirma — ruling do ledger), cancelamento pelo app,
  assistência 24h com 12 acionamentos/ano (a fonte é o comunicado da Justos de 13/03/2026 publicado pela Revista
  Apólice, não um artigo da central: citar assim e levar a pergunta ao pedido de merge). Sem número de SAC.
- `material_de_venda.md`: `.superpowers/sdd/justos/pesquisa-justos.md` (quem pode, vantagens do anual, objeções com
  resposta honesta). Reputação **sem números** do Reclame Aqui ("reputação: consulte o Reclame Aqui"; ruling do
  ledger, diverge da seção 8 do HTML, que cita RA1000 e nota 8,3: registrar no pedido de merge). Sem nome de
  concorrente difamado, sem promessa de desconto.
- Cada arquivo: 1ª linha `<!-- fonte: título, versão, URL ou caminho -->`; blocos `### assunto` ≤ 6.000 caracteres.

**Specs:** `cada bloco ≤ 6000 caracteres`; `1ª linha é o comentário de fonte`; `os três arquivos viram um bloco por ###`;
`sem "1 por mês" na assistência 24h`; `sem telefone de SAC`; `sem "Reclame Aqui" seguido de número` e `sem "1 carro"`
no Pix (por `include?`, sem regex); `versão da Universal intocada` (já coberto no T1).
**Guardas B3:** nenhuma. **Pronto quando:** specs escritos e o pedido de OK de gasto pronto para o pedido de merge
(custo só quando uma conta contratar: não há agente Justos em produção no deploy). Commit só dos três `.md`, da remoção do
`.keep` e do spec (R-P4).

### T18 — Telas do Justos (PR2) — segue o desenho já aprovado da Bia; Histoire + prints 1440/390 + diretor de arte antes de "pronto"; **aprovação do Rodrigo vai no pedido de merge** (R-P2)

**Arquivos**
- Criar `TELA/components/pagina/AcessoDaCorretoraJustosForm.vue` (passo 2: ID da corretora na Justos, CNPJ, comissão
  10–25% com `ChoiceSelect` de 16 opções, padrão 10; mesmo comportamento de estado/erro do `AcessoDaSeguradoraForm.vue`;
  comissão editável depois só pelo administrador, com PATCH próprio).
- Modificar `TELA/constants/contratados.js` (`MODELO_JUSTOS = 'seguro_auto_justos'`, descritor `{ icone: 'i-lucide-car',
  prefixo: 'AGENTS.CONTRATADOS.JUSTOS', acesso: 'broker_e_cnpj', destino: () => ({ name: 'autonomia_contratado_justos' }) }`, R-P30),
  `TELA/components/pagina/GavetaDoContratado.vue` (mapa ganha `broker_e_cnpj`), `app/javascript/dashboard/api/autonomia/contratados.js`
  (`conferirAcesso(agentId, campos)` manda o objeto como veio — a Bia segue mandando `{ login, senha }`, spec dela
  intocado — e `salvarComissao(agentId, percentual)` = `PATCH .../acesso_da_seguradora`; R-P31),
  `TELA/utils/contratado.js` (textos de `comissao_fora_da_faixa` e `acesso_pendente`; R-P31),
  `app/javascript/dashboard/routes/dashboard/autonomia/autonomia.routes.js` (rota `autonomia_contratado_justos`, path
  `accounts/:accountId/agents/prontos/seguro_auto_justos`,
  `meta: { ...agentsManageMeta, featureFlag: FEATURE_FLAGS.AGENTE_SEGURO_AUTO_JUSTOS }`,
  `beforeEnter: [ensureAutonomiaEnabled, comFlags(FEATURE_FLAGS.AGENTE_SEGURO_AUTO_JUSTOS)]`,
  `props: { modelo: 'seguro_auto_justos' }`, **antes** da rota `:modelo`; R-P31),
  `app/javascript/dashboard/i18n/locale/{en,pt_BR}/agents.json` (`AGENTS.CONTRATADOS.JUSTOS.{CARTAO,MODELO,ACESSO}` com
  a mesma forma das chaves da Universal; conversa de exemplo do exemplo 1 com dados inventados e nome "Duda").
- Specs: `TELA/specs/contratados/AcessoDaCorretoraJustosForm.spec.js`; acrescentar em `autonomia.routes.spec.js` e
  `descritoresDosContratados.spec.js`; story `TELA/stories/Contratado.story.vue` ganha o modelo.

**Specs (vitest)**
- form: `confere com broker_id, CNPJ e comissão`; `CNPJ vazio mostra erro no campo`; `quem não administra vê o estado sem campos nem comissão` (R11);
  `comissão é ChoiceSelect, sem <select>`; `recusado mostra o aviso com cadastrar de novo`.
- rota: `prontos/seguro_auto_justos casa a rota do Justos, não :modelo`; `sem a flag do Justos vai para home`.
- descritores: `Justos tem ícone, prefixo, rota e formulário`.

**Guardas B3:** email protection lint (inclui stories), vitest de `modules` (rota nova), `pnpm i18n:fork:check` (texto
pt com "ganh"/"perd", como "perda total" ou "ganha pontos", pede decisão em `scripts/i18n-pacotes/fora-do-pacote.json`;
R-P32). **Pronto quando:** prints reais 1440/390 aprovados pelo diretor de arte; eslint limpo; prints anexados ao pedido
de merge para a aprovação do Rodrigo (R-P2).

### T19 — Guia e Central de Ajuda (PR2) — depois do T18

**Arquivos**
- Modificar `lib/operator_guide/porques.md` (bloco `### contratar_agente_seguro_auto_justos`, `rota: autonomia_contratado_justos`,
  no padrão do bloco da Universal, `porques.md:1308-1316`: onde fica, pré-requisitos (seguros/corretora, flag
  `agente_seguro_auto_justos`, chave de IA da conta, ID da corretora e CNPJ), passos 1–7, gotchas (só anual, comissão
  10–25% só administrador, login conferido na Justos, Justos não cancela proposta nem informa pagamento pela API,
  7 dias grátis e R$ 197/mês)); os gerados `lib/operator_guide/guia-produto.md`, `lib/operator_guide/pacotes/**/guia-produto.md`
  e `app/javascript/dashboard/helper/guideRouteRegistry.js` **pelo artefato da CI** (ou a mesma linha aplicada à mão
  nas cópias, dito no relatório — lição D4-34).
- Criar `lib/central_de_ajuda/11/11.16-contratar-o-agente-pronto-de-seguro-auto.md` (frontmatter como `11.15`:
  `requer: agente_seguro_auto_justos`, evidências da rota nova).
- Rodar `pnpm guia:check` e `pnpm central:check` (permitidos) e colar a saída no relatório.

**Guardas B3:** trava do Guia (`guia-trava.yml`), `central:check`, `formatos_spec` (artefato da CI). **Pronto quando:**
os dois checks verdes ou o gerado aplicado pelo artefato.

---

## 5. Ordem de execução e paralelismo

Tudo em sequência, uma tarefa por vez, e o implementador de cada uma commita (ledger, R-P1). Paralelo não existe
nesta worktree: o índice git é um só.

| Ordem | Tarefa | Depende de | Por que nesta posição |
|---|---|---|---|
| 1 | T1 | — | base por modelo; T3 edita o mesmo `contratados.rb` depois |
| 2 | T2 | — | acesso por fornecedor (cria `fornecedores.rb`) |
| 3 | T4 | — | telas por modelo |
| 4 | T3 | T1 | catálogo e porta |
| — | PR1: CI verde, revisor, pedido de merge | T1–T4 | o PR2 empilha sobre o PR1 |
| 5 | T5 | PR1 | flag, catálogo, fornecedor, códigos, rodadas |
| 6 | T6 | T5 | cliente usa `Justos::Codigos` |
| 7 | T7 | T5 | tabelas; comissão lê `Fornecedores.comissao` |
| 8 | T16 (rascunho) | T5 | instrução cedo; aprovação vai no pedido de merge |
| 9 | T8 | T2, T5, T6, T7 | acesso Justos e comissão |
| 10 | T9 | T6 | peças puras sobre as fixtures |
| 11 | T10 | T6, T7 | peças com IO, `Falta`, motivos |
| 12 | T15 | T5, T7 | `responder.rb#media` antes do T11 |
| 13 | T17 | T5 | base a partir do rascunho |
| 14 | T11 | T6, T7, T10, T15 | núcleo de entrega, risco alto, sozinho |
| 15 | T12 | T8–T11 | cotar |
| 16 | T13 | T12 | registry e `recusa_registro_spec` em sequência |
| 17 | T14 | T13 | idem; caminho do dinheiro |
| 18 | T18 | T4, T8 | telas no desenho da Bia |
| 19 | T19 | T18 | Guia e Central |

Arquivos com mais de um escritor (a ordem acima garante um por vez): `SVC/tools/registry.rb` e
`recusa_registro_spec.rb` (T12 → T13 → T14); `responder.rb` (T15 → T11); `contratados.rb` (T1 → T3 → T5);
`acesso_da_seguradora.rb` e o controller do acesso (T2 → T7 → T8); `fornecedores.rb` (T2 → T5);
`constants/contratados.js` e `GavetaDoContratado.vue` (T4 → T18); `en.yml`/`pt_BR.yml` (T8 → T10).

---

## 6. Foco da revisão (modos de falha e teste dono)

| # | Modo de falha | Teste dono |
|---|---|---|
| R1 | Venda sai **mensal** (PUT ou convert sem `policy_type: annual`, ou sem `installments`) | T6 `gravar_anual manda policy_type annual`, `propor recusa corpo sem annual/installments`; T11 `PUT antes do PDF`; T14 `à vista: PUT annual, convert annual` |
| R2 | **Preço errado** mostrado (de `plans[].price`/`annual_price`/PUT) | T9 `planos nunca lê price`; T9 preços da fixture; T12 `3454,08 e não 3631,32`; T14 `10x: total da faixa 5–10` |
| R3 | **Código FIPE/ano vindo do modelo** ou carro fora do perfil cotado | T10 `uma versão: fipe_code da consulta`, `FIPE 260 mil`, `21 anos`; T12 `corpo com vehicle_fipe_code da consulta` |
| R4 | **PII ao modelo/log/banco em claro** (nome/nascimento/sexo do CPF, CPF, placa, e-mail) | T6 `log sem URL/CPF/placa/Bearer`; T7 `dados pessoais cifrados`; T10 `segurado nunca devolve`; T12 e T14 `retorno sem ...` |
| R5 | **Comissão exposta** (modelo, cliente, não-administrador, log) | T6 `precificar sem commission_amount`; T8 `GET/jbuilder sem comissão para não-administrador`; T9 `preços sem commission`; T12 `retorno sem comissão` |
| R6 | **Proposta/cotação duplicada** ou segundo convert por dado corrigido | T12 `mesmo pedido: nenhuma chamada`; T14 `chamada idêntica`, `e-mail diferente → proposta_ja_gerada`, `link falhou` |
| R7 | **PDF de plano errado** ou PDF antes do PUT; falha do PDF trava a venda | T11 `PDF guardado é o do plano recém-gravado`, `plano_mudou`, `falha não impede`; T13 `escolher roubo_e_furto`; T12 `PDF 500` |
| R8 | **Base da Bia re-semeada** (cron compara com a versão errada, pasta errada) | T1 `versão dourada da Universal`, `BaseEmDiaJob não enfileira a Universal em dia`, `semear! usa a pasta do modelo` |
| R9 | **Bia quebrada** (cartões, mídia, porta, acesso, telas) | specs da Bia sem edição (CI); T11 `cartão sem posicao continua depois`; T15 `Universal sem anexos anteriores`; T2 specs de `ConferirAcesso` intactos; T4 sem chave de i18n movida |
| R10 | **Acesso de outra conta** / ferramenta para agente sem acesso ok | T8 `agente de outra conta → 404`; T12 porta (agente comum, sem acesso ok) |
| R11 | **Credencial ou comissão alterável por quem não é administrador / pelo Guia** | T8 `PATCH por não-administrador`; `SO_NA_TELA_DO_GUIA`; T18 `quem não administra vê sem campos` |
| R12 | **Pergunta de condutor jovem** ou `under_24` errado | T12 `22 anos → true`, `41 anos → false`; T16 instrução sem a pergunta |
| R13 | **Renovação sem bônus/CI** ou CI enviado em seguro novo | T12 renovação; T14 `ci_code só na renovação`, `falta_codigo_ci` |
| R14 | **Apólice anterior esquecida** depois do turno em que chegou | T15 `PDF de 3 mensagens antes entra` |
| R15 | **Turno superado posta PDF sem resposta** | T11 `turno descartado: nenhum PDF`; T12 `turno superado: não cota` |
| R16 | **Serviço de token fora** derruba o turno com 5xx | T6 `variável ausente`/`timeout → indisponível`; T12 `indisponível: nota e texto de passar` |
| R17 | **Instrução promete o que não existe** (ferramenta, desconto, SAC) | T16 `só cita ferramentas do catálogo`; T17 `sem SAC` |

---

## 7. Rastreabilidade do aceite (seção 14 do HTML)

| Item do aceite | Tarefa(s) | Teste(s) | Quando |
|---|---|---|---|
| 1. PR1 e PR2 no ar, "ok SHA" | todas | CI + conferência da Orquestração | **pós-merge** |
| 2. Aparece em "Prontos para contratar" só para seguros/corretora, 7 dias grátis, R$ 197 | T5, T18 | T5 catálogo/liberado/Gratis; T18 descritor/rota | código: PR2; ver na conta: **pós-merge** |
| 3. brokerId + CNPJ com login real; comissão 10–25 padrão 10 | T2, T6, T7, T8, T18 | T6 conferência; T7 faixa; T8 POST/PATCH; T18 form | PR2 |
| 4. `under_24` pela idade (ou pelo cliente), nunca pergunta | T10, T12, T16 | T12 `22 anos`/`41 anos`; T16 instrução | PR2 + teste ao vivo **pós-merge** |
| 5. Cotação personalizada do exemplo 10 com ajuste dito | T9, T12 | T9 `300 mil → 250 mil`; T12 `4º plano personalizado` | PR2 + ao vivo **pós-merge** |
| 6. Roteiro ao vivo exemplos 1–7, 10, 11 PASS; 8 e 9 em teste simulado | T10, T12, T14 (8, 9) | T10 `CPF sem nascimento`; T14 `convert 422` | 8/9: PR2; roteiro: **pós-merge** |
| 7. Toda proposta anual (PDF por e-mail) | T6, T11, T14 | R1 | código: PR2; PDF por e-mail: **pós-merge** |
| 8. Preço = simulação = PDF da cotação = PDF da proposta | T9, T11, T14 | R2; T11 ordem PUT→PDF | código: PR2; conferência dos PDFs: **pós-merge** |
| 9. PDF do Completo/Personalizado seguido das 3 opções; outra opção → PDF dela sem nova cotação | T11, T12, T13 | T11 `antes da fala`; T13 `escolher roubo_e_furto` | PR2 + ao vivo **pós-merge** |
| 10. Nenhuma pergunta repetida | T12 (campos opcionais guardados), T14 (usa o guardado), T15, T16 | T14 `e-mail guardado`; T15 | ao vivo **pós-merge** |
| 11. Apólice em foto ou PDF lida e usada | T15, T16 | T15 | PR2 + ao vivo **pós-merge** |
| 12. Avisos antes do link e declarações no resumo | T14 (`avisos`, `cliente_confirmou_resumo`), T16 | T14 `resumo não confirmado`; T16 | ao vivo **pós-merge** |
| 13. Teste automático: retorno sem nome, nascimento, sexo do CPF | T10, T12, T14 | T12/T14 `retorno sem ...` | PR2 |
| 14. Renovação envia insurer_code, bônus e ci_code; sem apólice cota como novo | T12, T14 | T12 renovação; T14 `ci_code` | PR2 |
| 15. CI verde, revisor aprovou, Guia e Central | T19 + revisão | `guia:check`, `central:check` | PR2 |
| 16. Worktrees, branches e snapshots removidos | — | checklist de limpeza | **pós-merge** |

---

## 8. Perguntas abertas e rulings propostos

| # | Ruling | Por quê | Custo se errado |
|---|---|---|---|
| R-J1 | Credencial da Justos nas colunas `login`/`senha` com mapa por fornecedor (sem migration) | zero risco à Bia e ao "grava só se conferido"; YAGNI: dois campos bastam | fornecedor com 3+ campos pede migration depois; um PR |
| R-J2 | Comissão como coluna do acesso, não no `config` do agente | a escrita de credencial/comercial já é admin-only e só tela nesse controller; não vaza pelo PATCH genérico do agente | se o Rodrigo quiser comissão por cotação, muda a origem (um campo) |
| R-J3 | Tabela própria `autonomia_cotacoes_de_auto` | estado da Justos (quote_id, gravação, PDF, simulações) não cabe no `CotacaoDeViagem`; dado pessoal cifrado numa coluna | nenhum relevante; tabela a mais na exclusão da conta (coberta) |
| R-J4 | 4ª ferramenta `escolher_plano_seguro_auto`, e `simular` com `escreve? = false` | com as 3 rodadas do Justos (R-P21) vale a `UmaEscritaPorTurno`, que deixaria uma só simulação por turno se ela "escrevesse"; separar "quanto fica" de "quero esse" deixa o PUT (que define a proposta) explícito; divergência com as 3 ferramentas do HTML registrada no PR (R-P34) | o modelo pode confundir simular/escolher → coberto pela instrução e pelo teste ao vivo |
| R-J5 | PDF baixado na ferramenta (blob com finalidade + varredor), não na hora de postar | `pdf_vai_junto` verdadeiro (lição D3-22) e o PDF é garantidamente o do plano recém-gravado | blob órfão até 30 min se o turno for descartado (varrido) |
| R-J6 | `under_24` também pela idade do condutor principal | extensão direta do ruling do ledger (quem precifica é o condutor) | sobretaxa a mais se a Justos tratar diferente; registrar no PR junto da pergunta já aberta |
| R-J7 | `condutor_jovem_no_preco` volta ao modelo | a declaração do resumo ("ninguém com menos de 24 dirige") seria falsa para segurado < 24 | revela a faixa de idade do dono do CPF (menos que o preço já revela) |
| R-J8 | **PDF antes da fala** via cartão `posicao: 'antes'` (T11) | o aceite 9 pede "PDF seguido das 3 opções"; postado sob o lock logo antes da 1ª mensagem preserva "sai só se a resposta sai" | é mudança no núcleo de entrega (Responder/ChunkedDeliveryJob). Se o revisor bloquear, alternativa: cartão depois da resposta (como a Bia) e o Rodrigo aceita a ordem invertida no aceite 9 |
| R-J9 | Fotos anteriores relidas só antes da 1ª cotação; PDFs sempre (até 3) | foto custa tokens de visão a cada turno; depois da cotação o estado já tem a apólice | foto de apólice mandada depois da cotação só é lida no turno em que chega |
| R-J10 | `prontas: []` no Justos e `liberado?` sem as flags das prontas quando o modelo não tem prontas | CPF e CEP vêm da própria Justos | nenhum para a Bia (regra igual quando há prontas) |
| R-J11 | Link como botão pelo caminho da Bia, com `https://justos.app.link` na instrução | `Interacao::Enderecos.do_dono` só libera host do dono | se a Justos trocar o domínio do link, o botão some até mudar a instrução |
| R-J12 | Rota própria `autonomia_contratado_justos` em vez de reusar `:modelo` | a rota genérica é guardada pela flag da Universal e o gerador do Guia lê uma flag por rota | uma rota por modelo (aceitável até haver 3+ modelos) |
| R-J13 | 401 com Bearer do cache → um login novo e uma repetição | o 401 não processou nada; não é retry de rede | nenhum (laço limitado a 1) |
| R-J14 | Correção de dado depois da proposta → `proposta_ja_gerada` + equipe, sem segundo convert | a Justos não cancela proposta pela API (plano 5 "Ajustes") | cliente que corrige o e-mail espera a equipe |

Pendências que não são deste plano (já no ledger/HTML): dono e proteção do serviço de token (risco aberto, não bloqueia);
confirmação da Justos sobre `under_24` no segurado jovem; proposta parcelada real (10x) com OK do Rodrigo antes do
teste ao vivo; OK de gasto da base (T17) e aprovação da instrução (T16) e das telas (T18), todos no pedido de merge
(R-P2); a fonte dos 12 acionamentos e a reputação sem números (R-P29); o regime de 3 rodadas do Justos (R-P21).
