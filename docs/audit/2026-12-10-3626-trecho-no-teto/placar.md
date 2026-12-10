# #3626: o trecho cabe inteiro no prompt, main contra PR

10/12/2026. **main** = `0c40dac510` (origin/main, a base do PR); **PR** = `338f5f0e20`. Vale só para material lido ou
relido depois do deploy: os trechos já gravados ficam como estão até o material ser lido de novo.

## O que mudou

Na main, o corte por seção media só o corpo (até 1.500 caracteres) e punha o caminho e os títulos na frente; o prompt
entregava os primeiros 1.500 (`PromptBuilder::SNIPPET_MAX_CHARS`). Trecho com caminho longo perdia o fim no prompt.
No PR, o teto (1.600) conta o trecho inteiro, e o prompt entrega os mesmos 1.600: nada do fim some. O corpo fica com
pelo menos 60% do teto; caminho maior que isso perde o começo (`…` + o fim do caminho), nunca o corpo.

## Sem IA (de graça)

### Site real (página inicial pública da conta 24, salva em 09/12, a mesma do placar do 2c)

| lado | trechos | de seção | de item | médio | maior | acima de 1.500 | acima de 1.600 |
|---|---|---|---|---|---|---|---|
| main | 133 | 29 | 104 | 223 | 1.697 | 2 | 2 |
| PR | 133 | 29 | 104 | 224 | 1.486 | 0 | 0 |

Na main, os 2 trechos acima de 1.500 perdiam no prompt o fim da seção (197 e 146 caracteres): o guia "IA para
consórcio" e o convite da comunidade no WhatsApp. Os dois textos também estão em trechos de item, que o prompt entrega
inteiros; no PR, estão no trecho de seção e no de item.

### Planilha (bases do placar do 2b, #3610)

| base | lado | de seção | de item | médio | maior |
|---|---|---|---|---|---|
| xlsx | main = PR | 21 | 76 | 559 | 956 |
| csv | main = PR | 13 | 33 | 321 | 707 |
| pptx | main = PR | 5 | 10 | 585 | 841 |
| csv largo (gerado para forçar o teto) | main | 13 | — | 1.091 | 1.435 |
| csv largo | PR | 14 (+8%) | — | 1.013 | 1.309 |

Nas bases do 2b, os trechos são idênticos nos dois lados: nenhuma fileira de cabeçalho nem grupo se separou. No CSV
largo, o grupo da planilha deixa 200 caracteres para o caminho (`PlanilhaBlocos::ESPACO_DO_CAMINHO`) e sai um trecho a
mais.

### TXT, MD e DOCX (bases sintéticas da régua)

| base | lado | de seção | de item | médio | maior |
|---|---|---|---|---|---|
| txt | main | 6 | 51 | 1.446 | 1.605 |
| txt | PR | 6 | 51 | 1.436 | 1.577 |
| md | main = PR | 17 | 20 | 450 | 729 |
| docx | main = PR | 16 | 25 | 574 | 1.008 |

O leitor de TXT junta as linhas de um parágrafo quando cabem em `CortePorSecao::MAXIMO` (agora 1.600). Nenhuma linha
do `txt.txt` foi partida no meio, nos dois lados. Parágrafo de TXT entre o espaço do corpo e 1.600 caracteres
(uma faixa de poucos caracteres, o tamanho do caminho) é fatiado no fim de frase em vez de linha a linha.

### Chunker e ResumoPorSecao

Não mudam: o PR não toca no `Chunker` nem no `ResumoPorSecao`, e os dois não leem `CortePorSecao::MAXIMO`.

Não medida: a planilha real do 2b (`xlsx-real`, baixada por `baixar_reais.sh`) não tinha cópia local, e a medida ficou
com as bases sintéticas acima.

## Com IA (resposta e juiz)

No M4, banco de teste `chatwoot_test_3626` (serviços de teste do MacCluster), Ruby do MacCluster, flags de produção da
régua, `RESPOSTA=1`. Base: o site real acima, servido local. Gabarito: o de detalhe do 2c (18 perguntas, 2 de fora)
mais 4 perguntas cuja resposta está no fim das seções longas, o que a main corta no prompt (22 perguntas, 20
respondíveis). Fora do repo: o gabarito traz o texto do site.

| lado | trechos (entradas) | maior | hit@1 | hit@5 | MRR | acerto | recusa certa | de onde veio | custo real |
|---|---|---|---|---|---|---|---|---|---|
| main | 29 (133) | 1.697 | 0,65 | 1,00 | 0,81 | 0,90 | 1,00 | 0,95 | US$ 0,204 |
| PR | 29 (133) | 1.486 | 0,60 | 1,00 | 0,79 | **1,00** | 1,00 | **1,00** | US$ 0,205 |

O PR rodou em duas vezes: a primeira parou no teto da rodada com 17 respondidas, e as 5 que faltaram (as 4 novas e uma
de fora) rodaram no mesmo agente, sem ler o site de novo. Custo real somado no banco de teste (`crm_ai_usage_events`:
classificação, resposta e juiz): **US$ 0,409** de um teto de US$ 0,50.

## Leitura

- **As duas erradas da main são as do fim cortado.** "tem comunidade no whatsapp?" e "a comunidade tem grupo pra
  corretor de plano de saúde?": na main, o trecho da seção "Fala comigo." tem 1.646 caracteres e o prompt entrega os
  primeiros 1.500, que param em "comunidade Rodrigo Victo". A resposta da main foi "não tenho a informação de que a
  comunidade funciona no próprio WhatsApp". No PR, o trecho inteiro chega ao prompt e as duas saem certas.
- **O guia de consórcio acertou nos dois lados.** O fim cortado na main está também num trecho de item, inteiro no
  prompt, e a busca o trouxe.
- **As outras 16 respondíveis e as 2 de fora empatam.** Só muda a redação.
- **hit@1 0,65 → 0,60** é uma pergunta que caiu do 1º para o 2º lugar (hit@5 1,00 nos dois): no PR, o corpo do trecho
  com caminho longo é um pouco menor, e a ordem muda. A resposta dela continuou certa.

Saída bruta por pergunta fora do repo: traz o texto do site.
