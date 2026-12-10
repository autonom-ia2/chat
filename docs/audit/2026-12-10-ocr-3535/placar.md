# #3535: placar com IA do OCR com posição, main contra PR

10/12/2026, no M4, banco de teste `chatwoot_test_3535` (serviços de teste do MacCluster, 127.0.0.1:55432, Redis db 9),
Ruby do MacCluster com as gems que faltavam numa pasta à parte. Uma rodada por vez, `RESPOSTA=1` (resposta e juiz),
flags de produção da régua. **main** = `f46f8146ce` (a base do PR, só os arquivos que o PR muda); **PR** = `3afb09086e`.
O OCR é o tesseract local (5.5.2, `por`): custo de IA zero por página; só a medida é paga.

- **escaneado**: `script/rag_placar/bases/escaneado.pdf` (contrato de escola de idiomas, 4 páginas de imagem), gabarito
  `gabaritos/escaneado.yml` (34 perguntas, 26 respondíveis).
- **foto**: `script/rag_placar/bases/foto-1.jpg` a `foto-5.jpg` (cardápio e regras de uma marmitaria), gabarito
  `gabaritos/foto.yml` (30, 24).
- **PDF misto**: montado para esta medida, fora do repo: um glossário digitado (texto no PDF) seguido das 4 páginas do
  escaneado. Gabarito `escaneado.yml`: as perguntas são todas das páginas de imagem.

## Resultado

| base | lado | trechos (entradas na busca) | hit@1 | hit@5 | MRR | acerto da resposta | recusa certa | custo da rodada | por resposta* |
|---|---|---|---|---|---|---|---|---|---|
| escaneado | main | 40 (40) | 0,73 | 0,88 | 0,83 | 1,00 | 0,88 | US$ 0,142 | US$ 0,0042 |
| escaneado | PR | 10 (20) | **0,88** | **1,00** | **0,94** | 1,00** | 1,00** | US$ 0,206 | US$ 0,0066 |
| foto | main | 28 (28) | 0,79 | 0,88 | 0,85 | 0,96 | 1,00 | US$ 0,108 | US$ 0,0036 |
| foto | PR | 6 (6) | **0,88** | **1,00** | **0,92** | **1,00** | 1,00 | US$ 0,121 | US$ 0,0040 |
| PDF misto | main | 5 (5) | 0,00 | 0,00 | 0,00 | 0,04 | 1,00 | US$ 0,087 | US$ 0,0026 |
| PDF misto | PR | 14 (24) | **0,92** | **1,00** | **0,96** | **1,00** | 0,88 | US$ 0,247 | US$ 0,0073 |

\* custo da rodada dividido pelas perguntas respondidas, com a resposta e o juiz juntos.
\*\* a rodada parou no teto de US$ 0,30 com 31 das 34 perguntas respondidas (as 3 que faltaram são de fora da base).

Gasto total das 6 rodadas: **US$ 0,91** de um teto de US$ 2.

## Leitura

- **PDF misto: a main não lê as páginas de imagem.** Ela fica só com o glossário digitado (5 trechos) e não acha nenhuma
  das 26 respostas; no PR as páginas de imagem passam pelo OCR na ordem e tudo é achado (hit@5 1,0, acerto 1,0).
- **Escaneado e foto: a busca acha mais na primeira posição** (hit@1 de 0,73 para 0,88 e de 0,79 para 0,88; hit@5 1,0
  nos dois). Na main, o texto do OCR vira dezenas de pedaços curtos (média de 87 a 166 caracteres); no PR a página vira
  seções pela posição na folha (título pela altura da letra, parágrafo pelo espaço, fileira de tabela numa linha só).
  Na foto, "ovo a mais quanto cobram" estava errado na main: o preço tinha ficado num pedaço separado do item.
- **A recusa de 0,88** vem de uma pergunta só, "posso pagar com cheque?", com a mesma resposta nos dois lados ("não
  aceitamos cheque; boleto, Pix ou cartão"): o contrato lista as formas de pagamento e o juiz conta a negativa como
  inventada. Não é a leitura.
- **O custo por resposta sobe** (de ~US$ 0,003-0,004 para ~US$ 0,004-0,007), porque cada trecho é a seção inteira. O
  maior trecho tem 848 caracteres, abaixo do corte do prompt (1.500, #3626).
- **Tempo de OCR por página no M4** (página A4 a 300 DPI, tesseract `por`): ~1,2 s por página de texto cheio e 0,3 s na
  página curta. O hOCR (texto com posição) custa o mesmo que o texto puro: é a mesma passada do tesseract.
- **Erros de OCR do papel** aparecem igual nos dois lados ("octetaria" no lugar de "secretaria", "turma € horário"):
  vêm da imagem escaneada, não do PR.
- **Limite conhecido do PDF misto**: as páginas de imagem entram na mesma árvore de títulos do PDF. No misto montado, o
  título do glossário ("Guia Rápido…") ficou como pai do título do contrato escaneado no caminho dos trechos. Num PDF
  real (um documento só, com páginas escaneadas no meio), é o mesmo comportamento das páginas digitadas.

## Comando

```bash
grep -m1 '^OPENAI_API_KEY=' <segredos> | cut -d= -f2- | TETO_USD=0.35 RESPOSTA=1 SAIDA=<fora do repo> \
  script/rag_placar/rodar.sh "pdf:script/rag_placar/bases/escaneado.pdf:docs/audit/2026-10-31-rag-v2-f0/gabaritos/escaneado.yml"
# foto: "foto:<foto-1.jpg>,...,<foto-5.jpg>:<gabaritos/foto.yml>"; misto: "pdf+misto:<misto.pdf>:<gabaritos/escaneado.yml>"
```

Com `RAG_PLACAR_RUBY` (o Ruby do MacCluster), `RAG_PLACAR_BANCO=chatwoot_test_3535`, `POSTGRES_HOST/PORT` e `REDIS_URL`
dos serviços de teste. O banco e as pastas da medida foram apagados no fim.
