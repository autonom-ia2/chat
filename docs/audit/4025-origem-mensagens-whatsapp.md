# Origem das mensagens sincronizadas do WhatsApp

Issue: #4025.

## Escopo autorizado

- Identificar ecos do WhatsApp como "Enviado pelo WhatsApp", sem atribuir a autoria ao responsavel pela conversa.
- Abrir PR em rascunho, sem merge ou deploy.
- Nenhum acesso a producao, banco, Rails ou chamada paga de IA nesta entrega.

## Decisoes

- Alteracao exclusivamente de apresentacao: baloes, avatar/dica, audio, citacoes, previa da lista e buscas.
- A marca `external_echo` e combinada com a caixa WhatsApp oficial ou API/WAHA. Ecos de outros canais nao recebem esse rotulo.
- O responsavel e os filtros de atribuicao continuam usando os dados da conversa, separados da origem da mensagem.
- Sender, integracoes e `c2y_phone_author_id` historicos nao sao alterados. O ultimo campo permanece somente no agrupamento visual legado.
- Mensagens comuns do painel preservam nome e avatar do remetente. Citacoes nao verificadas continuam sem autoria.
- Textos atualizados em en e pt_BR; sem migracao, nova variavel ou dependencia.

## Validacao local

- Dependencias fixadas pelo lockfile: `pnpm install --frozen-lockfile --ignore-scripts`. Sem alteracao de manifest ou lockfile.
- Regressao inicial focada: 56 testes passaram.
- A primeira rodada ampliada detectou consulta desnecessaria ao store de caixas para mensagens sem eco; corrigida com avaliacao condicionada ao eco.
- Reexecucao dos componentes afetados por esse problema: 159 testes passaram em nove arquivos.
- Validacao final ampliada: `pnpm test app/javascript/dashboard/components-next/conversa-canal/specs app/javascript/dashboard/components-next/conversa-canal/audio app/javascript/dashboard/components-next/Conversation/ListaDeConversas app/javascript/dashboard/components-next/message app/javascript/dashboard/modules/search --maxWorkers=1 --minWorkers=1`: 2082 testes passaram em 152 arquivos.
- `pnpm i18n:fork:check`: 62 catalogos, 63356 mensagens e seis pacotes verificados.
- ESLint dos arquivos JS/Vue alterados: zero erros, 48 avisos informativos de i18n. A base tem 43 avisos nos mesmos arquivos; o verificador de catalogos valida as novas chaves en/pt_BR.
- `git diff --check` e `sh bin/validate_push`: passaram.
- RSpec nao executado localmente: politica do repositorio exige CI.

## Chave por conta (21/12/2026)

Decisao do Rodrigo depois do review: medido em producao (30 dias), cerca de 64 mil ecos por mes mostram hoje um nome,
quase todos nas caixas WAHA da Hub2You. A mudanca passa a valer so onde a plataforma ligar.

- Chave da conta `eco_do_whatsapp_sem_autor` (`config/features.yml`, posicao 23 da `feature_flags_ext_3`, bit
  `1 << 22 = 4194304`), nasce desligada em todas as contas, inclusive nas novas.
- So da plataforma: `chatwoot_internal: true` tira a chave da lista do Super Admin (fora da nuvem do Chatwoot) e
  `hidden: true` a preserva quando alguem salva a conta no Super Admin (`with_hidden_features`); sem a `hidden`, esse
  salvar a desligaria. O administrador da conta nunca a ve. Liga e desliga por SQL, no bit.
- Desligada: o painel fica igual a `main` antes do PR. O eco mostra nome e foto de quem estava atribuido quando chegou
  (`c2y_phone_author_id`, #1941) no balao, no avatar e na dica, no audio, na citacao, na previa da lista, nas duas buscas
  e no sinal da conversa. O texto `ENVIADA_POR` voltou aos catalogos en e pt_BR.
- Ligada: o comportamento do PR ("Enviado pelo WhatsApp" com o rosto da caixa, sem o responsavel como autor).
- Um composable (`useEcoSemAutor`, em `useEcoDoCelular.js`) le a chave; as funcoes puras (`prefixoDoRemetente`,
  `continuaASequencia`) recebem `semAutor` no contexto. O servidor nao muda; sem migration.
- Achados BAIXO da revisao corrigidos: com a chave ligada, a sequencia de baloes nao quebra mais pelo responsavel
  congelado (todo eco e a mesma origem); fora da pele, o nome reserva do avatar e o mesmo texto da dica.
- Albuns (`agruparAlbuns.js`) continuam agrupando pelo responsavel congelado nos dois estados: o envio de um album pelo
  celular chega com o mesmo valor, e mudar ali nao muda nada visivel.

### Validacao da chave

- Regressoes dos dois estados nos specs que o PR ja tocava (balao com e sem pele, sequencia, citacao, audio, busca
  global, busca da lista, card, prefixo e sinal), Vitest com um worker, so os specs tocados.
- `pnpm eslint`, `pnpm i18n:fork:check` e CI no PR.

### Como ligar e desligar (Orquestracao, com OK do Rodrigo)

Ligar numa conta (`<ID>`): `UPDATE accounts SET feature_flags_ext_3 = feature_flags_ext_3 | 4194304 WHERE id = <ID>;`
Desligar: `UPDATE accounts SET feature_flags_ext_3 = feature_flags_ext_3 & ~4194304 WHERE id = <ID>;`
Conferir: `SELECT id, name, (feature_flags_ext_3 & 4194304) <> 0 AS eco_sem_autor FROM accounts WHERE id = <ID>;`
O painel le a chave ao carregar a conta: quem esta com o painel aberto ve a mudanca depois de recarregar a pagina.

## Publicacao

- Um unico push desta rodada depois das verificacoes locais.
- Hooks locais sem bootstrap do Husky; validacoes de lint e push executadas diretamente. Nenhuma configuracao permanente de hooks sera alterada.
- CI e validacao visual em ambiente publicado permanecem distintas da validacao local. Nenhum deploy autorizado.
