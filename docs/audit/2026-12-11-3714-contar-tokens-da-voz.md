# #3714 — contar os tokens da instrução do GPT-Live (11/12/2026)

Part of #3475.

## Problema

O GPT-Live recusa uma sessão cuja instrução passe de 16.384 tokens. O `Voz::CabeNoLive` estimava 3 bytes por token, e isso errava para os dois lados:
- na prosa, cortava a partir de ~11,7 mil tokens reais, e agentes de 45 a 60 KB perdiam o fim da instrução sem necessidade;
- na tabela de números, deixava passar instruções de ~31 a 49 KB que o Live recusava, e a ligação caía para a Realtime.

## Medida no Live (instruções sintéticas, sem dado de cliente)

| Conteúdo | 16.384 tokens (o200k_base) | 16.385 tokens |
|---|---|---|
| Prosa em português (4,26 bytes por token) | aceita (69.746 bytes) | recusada |
| Tabela de números (1,87 bytes por token) | aceita (30.640 bytes) | recusada |

O tokenizador é o o200k_base, e o teto vale para a instrução crua, sem nada somado. As medidas de antes também batem com essa conta: 68.437 bytes de prosa davam 16.079 tokens e passavam; 71.250 bytes davam 16.738 e eram recusados. Custo da medida: duas sessões abertas e fechadas na hora (centavos).

## Decisão

- **Contador:** a gem `tiktoken_ruby` 0.0.18, que é o tiktoken-rs com o vocabulário embutido. Conta sem rede e em poucos ms. Fica em `Autonomia::Agents::OrcamentoDeContexto`, reutilizável: o compilador da instrução de voz vai usá-lo. Rodrigo: "Sigo a recomendacao" (opção A, pela coordenadora Voz e vídeo - Ultra).
- **Teto:** 16.384 tokens menos uma margem de 64 (`TETO_EM_TOKENS` = 16.320). O nome mudou de `TETO` (que era em bytes) para que um chamador antigo falhe alto em vez de comparar bytes com tokens.
- **Ordem dos cortes:** a mesma de antes (mensagens antigas, depois a memória, depois o maior bloco da base). O bloco é cortado pela proporção de bytes por token dele mesmo.
- **Medida em produção:** a call grava `instrucao_do_live_cortada` com os tokens antes e depois e os bytes que saíram de cada parte, sem conteúdo.
- **Imagem:** o build de produção instala as gems do código-fonte (`force_ruby_platform`). Um estágio novo, `tiktoken`, compila a gem com cargo e clang, e o pre-builder copia a gem pronta. A camada do grpc não muda. O job `imagem-tiktoken.yml` compila esse estágio do zero no runner do deploy, confere a contagem e prova que o `bundle install` sem cargo aceita a gem.

## Memória e conferência em produção (pedido da Orquestração)

- **Memória.** O vocabulário o200k sobe ~50 MB no processo que o carrega. Medido no Ruby 3.4 com a gem real: o `require` sobe 0,5 MB e a carga 49 a 50 MB. Uma instrução de 71 KB é contada em ~1,1 ms. O job `imagem-tiktoken.yml` mede o mesmo no Linux da imagem (VmRSS).
- **Onde carrega.** A gem fica com `require: false` no Gemfile, e o vocabulário só carrega no primeiro uso (`OrcamentoDeContexto.contador`). Hoje só a ponte de voz conta: a `Ligacao#sessao` roda nela. O web e o worker não carregam nada.
- **Log da carga.** Cada carga deixa uma linha no log: `[orcamento_de_contexto] o200k_base carregado pid=… conferencia=10 memoria_mb=<antes>-><depois>`.
- **Conferência sem console.** Toda ligação do GPT-Live grava no meta `instrucao_do_live` = `{tokens, conferencia}`, e a conferência é 10 com o contador certo. Quando há corte, grava também `instrucao_do_live_cortada`.
- **Alerta com medição, sem reverter** (decisão do Rodrigo). A Orquestração lê três números em três momentos: antes do deploy, 30 min depois da primeira ligação pelo Live e 24 h depois. Os números são a memória disponível da máquina (`free -m`), a memória do contêiner `chatwoot-voz` (`docker stats`) e a linha `memoria_mb` do log. Com eles, a coordenadora decide o que fazer: mais memória, swap ou um processo dedicado. Os comandos, todos só de leitura, estão no pacote do PR.

## Validação

- Rubocop nos arquivos Ruby alterados (Ruby 3.4 no M4): sem ofensas.
- `python3 -B tests/instagram_testers/deploy-paths_test.py`: 18 testes ok. A versão divergente entre o Dockerfile e o lock faz o teste falhar (conferido).
- Os specs do `CabeNoLive` foram simulados com o mesmo tokenizador (tiktoken em Python), com todas as asserções conferidas. O rspec roda na CI.
- Revisões: `/code-review` (high) e Codex.

## Fica de fora

- Os acréscimos do Live durante a ligação (`SessaoLive::BYTES_DA_PARTE` e `MAX_DO_ACRESCIMO`) ainda estimam 3 bytes por token contra o limite de 500. Texto com números passa disso. Isso fica para outro PR, com o `OrcamentoDeContexto`.
- O compositor por prioridade da instrução de voz vem com o desenho da coordenadora.
