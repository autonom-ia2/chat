# #3422: consumo do GitHub Actions do fork (06/12/2026)

Em 05/12/2026 o GitHub desligou o Actions deste fork por escala de uso. Este registro guarda a medição de antes,
o método e as decisões, para comparar com a medição de uma semana depois do PR.

## Método

- Fonte: API do GitHub (`actions/runs` em janelas de 6 h e `actions/runs/{id}/jobs`), só leitura.
- Janela: 22/11 00:00 UTC a 06/12/2026 (14 dias). 4.971 runs; jobs lidos em 3.661 (sem `Fila - painel`,
  `skipped` e `startup_failure`).
- Minuto = duração de cada job (`completed_at - started_at`), arredondada para cima por job, como o GitHub conta
  minutos de runner. O repositório é público, então a API devolve custo zero; a régua é o tempo de máquina.
- Simulação de escopo: os arquivos reais de cada PR (`gh pr list --json files`) e o tempo real de cada spec, tirado
  dos artefatos `rspec-results-*` da última rodada verde da fila.

## Antes (14 dias)

Total: **125.098 min**, ~8.900 por dia, pico de 30.283 em 03/12.

| Workflow | Runs | Min | % |
|---|---:|---:|---:|
| Testes do fork | 629 | 108.580 | 86,8 |
| Instagram tester onboarding | 123 | 3.658 | 2,9 |
| Email protection | 496 | 3.566 | 2,9 |
| Deploy Autonomia | 143 | 2.814 | 2,2 |
| Deploy Hub2You | 142 | 2.750 | 2,2 |
| Guia - trava | 772 | 1.599 | 1,3 |
| Instagram admin integration | 508 | 1.016 | 0,8 |
| Fork translations | 629 | 667 | 0,5 |
| Outros | — | 448 | 0,4 |

Dentro do `Testes do fork`:

| Item | Min |
|---|---:|
| RSpec, 12 nós (~9,8 min de teste cada; a suíte soma ~126 min de exemplos) | 87.301 |
| Vitest, 2 nós | 9.194 |
| Rubocop + ESLint + Brakeman/bundle-audit (informativos) | 4.214 |
| Compilação do Vite de teste repetida em cada nó (4.126 compilações) | 10.464 |
| PR com suíte inteira (512 rodadas, média de 162 min) | 82.881 |
| Fila de merge (100 rodadas para 154 PRs, média de 184 min) | 18.395 |
| Rodadas canceladas por um push novo | 18.247 |
| Rodadas que falharam | 18.821 |
| Pushes que só trazem a main para a branch (61 rodadas) | 10.944 |

O setup de cada nó do RSpec é ~3 min, fora o Vite. O custo está na suíte inteira repetida a cada push do PR.

## O que está em jogo

O repositório é público e usa as máquinas padrão do GitHub: esses minutos não são cobrados. O problema é a escala,
a concorrência e o desligamento do Actions, não dinheiro. Os minutos servem de régua da carga.

## Cortes deste PR (não mudam o que é testado nem os checks obrigatórios)

| Corte | Economia estimada em 14 dias |
|---|---:|
| Vite de teste compilado uma vez por rodada (job `vite-test`) e repartido entre os nós | ~9.500 |
| Rubocop e ESLint só nos arquivos do PR; Brakeman e bundle-audit no `seguranca.yml` (semanal e quando as gems mudam) | ~2.700 |
| `Instagram admin integration` só quando mudam os arquivos das suas 5 specs | ~900 |

Subtotal: ~13.100 (10%).

O Vitest escopado ficou fora: faria o check obrigatório `Vitest` ficar verde sem testar (ver abaixo).

## Fila sem bypass (decidido em 06/12)

Verificação independente (sessão de coordenação, 06/12): dos 154 PRs mergeados de 22/11 a 06/12, 64 não tiveram
nenhuma rodada na fila de merge, porque o ruleset `main - fila de merge` deixava o administrador passar por cima. Com
OK do Rodrigo, o ruleset ficou sem `bypass_actors` em 06/12: todo merge passa pela fila. Isso soma até ~+11.800 min a
cada 14 dias (64 × ~184 min).

Cortes que deixam o PR testar menos porque "a fila roda tudo" (Vitest escopado, RSpec escopado) ficaram fora: o check
obrigatório ficaria verde sem testar.

## Decisões

- **A. RSpec do PR escopado: arquivado.** Com as travas pedidas (config, db, lib, enterprise, views, Gemfile e
  spec/support rodam tudo; citação em initializer, view, override do Enterprise ou classe base roda tudo), a simulação
  nos 531 PRs acrescentou só 9 rodadas às que a regra de tela da main (#3381) já pega: ~1.400 min (~1%).
- **B. Um push por rodada e main na branch só com conflito:** #3434. Até −10.900 min, mais parte dos cancelados.
- **C. 8 nós em vez de 12: não.** Economia de ~4.700 min depois do corte do Vite, com +~5 min por rodada no relógio.
  Reavaliar na medição de uma semana depois.
- **Specs lentas:** #3436 (a suíte foi de ~69 para ~117 min de exemplos desde 21/10).

Conta de chegada a cada 14 dias: este PR ~−13.100; #3434 até ~−10.900; fila sem bypass até ~+11.800. Saldo de ~−1.300
a ~−12.200, mais o que cair dos cancelados.

Risco aceito: os nós restauram o cache do Vite com `fail-on-cache-miss` depois de o job `vite-test` só consultar a
chave. Se o GitHub apagar a entrada entre um e outro (ou antes de um re-run), o nó falha e precisa de uma rodada nova.

Fora daqui: o `edited` do `Guia - trava` (economia de ~1% e risco de um "pulado" verde substituir um vermelho no
check obrigatório) e o passo "Desligar a blue" do deploy (produção).

## Depois

A preencher uma semana depois do merge, com o mesmo método.
