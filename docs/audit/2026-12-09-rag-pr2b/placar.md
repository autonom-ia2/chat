# PR 2b (#3536) — placar com IA, 09/12/2026

**Resposta curta.** Com a flag `rag_corte_formatos` (a de produção), a busca acha melhor em planilha, CSV e PowerPoint
e não piora a tabela longa; a resposta empata com o corte antigo nas perguntas medidas. O preço é o prompt: o trecho da
planilha passa a ter o tamanho do trecho de PDF, e a resposta sobre planilha custa mais que no corte antigo, que
mandava pedaços curtos. Por isso os grupos ficaram em 5 fileiras, não 10.

Gasto real desta frente: **US$ 2,37** do teto de US$ 3 (`crm_ai_usage_events` do banco de teste `chatwoot_test_1431`).

## Como foi medido

- M4 pelo MacCluster, snapshot do head do PR, banco de teste, flags de produção (`ingerir.rb`).
- Bases: `xlsx.xlsx` (F0), `csv.csv` e `pptx.pptx` (sintéticas, gabaritos em `gabaritos/`) e a **tabela longa** real e
  pública `xlsx-real` (2.900 linhas, tabela de preços de obra com formulários de composição de custo; 34 perguntas).
- Mais o placar dos formatos do #3607 (`script/rag_placar/formatos/`, o mesmo seguro fictício em XLSX, CSV e PPTX,
  `MEDIR_COMO_SISTEMA=1`, busca do atendimento com a reescrita e o corte do prompt), 1 rodada.
- **Busca:** hit@5 e MRR da pergunta crua, sem IA paga além dos embeddings. **Resposta:** o Answerer em modo de prova,
  julgado pelo juiz; li as respostas marcadas erradas.

## Busca: hit@5 / MRR

| base | flag desligada (corte antigo) | grupos de 10 | grupos de 10 + fileira como item | **grupos de 5 + fileira como item** |
|---|---|---|---|---|
| xlsx | 0,85 / 0,73 | 0,93 / 0,77 | 0,96 / 0,88 | **0,96 / 0,85** |
| tabela longa | 0,85 / 0,65 | 0,78 / 0,57 | 0,85 / 0,64 | **0,85 / 0,72** |
| csv | 0,96 / 0,84 | 1,0 / 0,83 | 1,0 / 0,89 | **1,0 / 0,91** |
| pptx | 0,90 / 0,80 | — | 1,0 / 0,89 | (não depende de N) |

- Só o grupo, na tabela longa, ficava longe da pergunta sobre um item ("qto custa a entrada provisória de energia"):
  o grupo de 10 fileiras parecido com todas as perguntas da aba. Nem 1 fileira por trecho resolveu (0,70 / 0,65), nem
  20 (0,81 / 0,57).
- O que resolveu: cada fileira do grupo também é **trecho de item**, e a busca devolve o grupo dela
  (`SecoesDosItens`), como a tabela do PDF. A fileira acha; o grupo vai ao prompt.
- A tabela de uma fileira só (o formulário "Codigo | Serviço : | <item> | Unidade:" da planilha real) não abre mais
  com o retrato "Colunas: ...": ele repetia o nome do item sem o preço e disputava a busca com a fileira de preço.

## Resposta (grupos de 10 + fileira como item)

| base | certas (juiz) | recusa certa | custo por resposta | flag desligada |
|---|---|---|---|---|
| xlsx | 24/24 (o teto de US$ 0,30 parou nas 24 primeiras) | — | US$ 0,013 | 24/24 nas mesmas; US$ 0,0066 |
| tabela longa | 17/18 (idem, 18 primeiras) | — | US$ 0,018 | 18/18 nas mesmas; US$ 0,0069 |
| csv | 23/23 | 5/5 | US$ 0,0094 | — (CSV não entrava) |
| pptx | 29/29 | 4/5 | US$ 0,0082 | — (PPTX não entrava) |

- Tabela longa, o erro: "quanto é a mobilização e quanto custa a hora da escavadeira?" A resposta dá a hora certa
  (R$ 260,15) e diz não ter a mobilização: o trecho dela (MOB-001) não veio. Pergunta de duas partes, na mesma aba de
  serviços; a desligada acertou.
- PPTX, a recusa "errada": "tem curso de japonês?" → "japonês não está entre os cursos oferecidos". Na leitura, a
  resposta se apoia na lista de cursos do material; aceitável.
- **Custo:** com grupos de 10, a resposta sobre planilha custou o dobro (xlsx) a 2,6 vezes (tabela longa) da desligada.
  O prompt leva até 12 trechos de até 1.500 caracteres (`PromptBuilder::SNIPPET_MAX_CHARS`); o grupo de 10 fileiras
  chega perto disso, como um trecho de PDF, e o pedaço do corte antigo tinha ~100 caracteres. Com grupos de 5 o trecho
  cai pela metade. **A resposta com grupos de 5 não foi medida** (o gasto chegou a US$ 2,37 do limite de parada de
  US$ 2,50); a busca com 5 foi.

## Placar dos formatos (#3607), 1 rodada, grupos de 10 + item

| | XLSX | CSV | PPTX |
|---|---|---|---|
| trechos (item) | 12 (8) | 11 (8) | 9 (25) |
| hit@5 · MRR no prompt | 1,0 · 0,88 | 0,9 · 0,80 | 1,0 · 0,80 |
| juiz | 10/10, fora 1/1 | 10/10, fora 1/1 | 9/10, fora 1/1 |
| no #3607 (corte antigo no XLSX) | MRR no prompt 0,84; 10/10 | — | MRR 0,85; 10/10 |

- PPTX, o "errado": "quanto tempo eu tenho pra avisar?" A resposta traz os 7 dias corridos, a contagem e o 0800, e
  acrescenta que o boletim de ocorrência é obrigatório no roubo. Na leitura, certa (o mesmo caso do PDF r2 no #3607).

## Reproduzir

```bash
grep -m1 '^OPENAI_API_KEY=' <segredos> | cut -d= -f2- | RAG_LINHAS_POR_TRECHO=5 RESPOSTA=1 TETO_USD=0.40 \
  SAIDA=$TMPDIR/rag_placar/saida/x script/rag_placar/rodar.sh xlsx:script/rag_placar/bases/xlsx.xlsx:docs/audit/2026-12-09-rag-pr2b/gabaritos/xlsx.yml
```

(A tabela longa: `xlsx:<pasta>/xlsx-real.xlsx:docs/audit/2026-12-09-rag-pr2b/gabaritos/xlsx-real.yml`, baixada por
`baixar_reais.sh`. Os formatos: `ruby script/rag_placar/formatos/gerar.rb <pasta>` e o comando do #3607 com
`csv:<pasta>/formatos.csv:$G`.)
