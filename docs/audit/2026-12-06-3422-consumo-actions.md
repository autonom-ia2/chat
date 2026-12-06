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

## Cortes deste PR (não tiram proteção: a fila roda tudo)

| Corte | Economia estimada em 14 dias |
|---|---:|
| Vite de teste compilado uma vez por rodada (job `vite-test`) e repartido entre os nós | ~9.500 |
| Rubocop e ESLint só nos arquivos do PR; Brakeman e bundle-audit no `seguranca.yml` (semanal e quando as gems mudam) | ~2.700 |
| Vitest pula em PR que não toca em nada que ele lê (`vitest_escopo.py`; 28% das rodadas de PR na simulação) | ~2.200 |
| `Instagram admin integration` só quando mudam os arquivos das suas 5 specs | ~900 |

Subtotal: ~15.300 (12%).

## Em decisão (Rodrigo, pela coordenação)

- **A.** RSpec do PR escopado ao que mudou; a fila segue rodando a suíte inteira. Na simulação, −24.000 (19%).
- **B.** Regra de trabalho: não trazer a main para a branch sem conflito; um push por rodada de correções. Até −10.900.
- **C.** De 12 para 8 nós: −4.600, com o RSpec ~40% mais lento no relógio. Recomendação: não.

Fora daqui: o `edited` do `Guia - trava` (economia de ~1% e risco de um "pulado" verde substituir um vermelho no
check obrigatório) e o passo "Desligar a blue" do deploy (produção).

## Depois

A preencher uma semana depois do merge, com o mesmo método.
