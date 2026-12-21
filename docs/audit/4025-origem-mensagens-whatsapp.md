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

## Publicacao

- Um unico push desta rodada depois das verificacoes locais.
- Hooks locais sem bootstrap do Husky; validacoes de lint e push executadas diretamente. Nenhuma configuracao permanente de hooks sera alterada.
- CI e validacao visual em ambiente publicado permanecem distintas da validacao local. Nenhum deploy autorizado.
