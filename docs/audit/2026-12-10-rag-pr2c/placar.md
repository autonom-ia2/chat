# PR 2c (#3618): placar com IA, main contra PR

10/12/2026, no M2, banco de teste `chatwoot_test_3618` (serviços de teste do MacCluster, 127.0.0.1:55432), Ruby 3.4.13
do MacCluster com as gems que faltavam numa pasta à parte. Uma rodada por vez, `RESPOSTA=1` (resposta e juiz), flags de
produção da régua (`FLAGS_DE_PRODUCAO` em `ingerir.rb`). **main** = `12b2657cd0` (a base do PR, exportada com
`git archive`); **PR** = `56bba969b5`. Os sites foram servidos por um servidor HTTP local (`link:http://127.0.0.1:...`),
o mesmo caminho do SafeFetch em produção.

- **site**: `script/rag_placar/bases/site.html`, gabarito `gabaritos/site.yml` (39 perguntas, 32 respondíveis).
- **txt**: `script/rag_placar/bases/txt.txt`, gabarito `gabaritos/txt.yml` (35, 28).
- **site real**: a página inicial pública do site da conta 24 (material 42), salva em 09/12. Gabarito de detalhe escrito
  para esta medida, fora do repo (18 perguntas: 16 de detalhe, uma resposta numa frase do meio de uma seção, e 2 fora).
  Ele mede o que a coordenadora pediu: se o trecho maior piora a pergunta de detalhe.
- **txt UTF-16**: o mesmo `txt.txt` em UTF-16LE com a marca do começo, gabarito `txt.yml`, só a busca.

## Resultado

| base | lado | trechos (seção + item) | hit@1 | hit@5 | MRR | acerto da resposta | recusa certa | custo da rodada | por resposta* |
|---|---|---|---|---|---|---|---|---|---|
| site | main | 41 | 0,88 | 0,94 | 0,91 | 0,97 | 1,00 | US$ 0,157 | US$ 0,0040 |
| site | PR | 15 + 9 | **0,94** | **1,00** | **0,96** | 0,97 | 1,00 | US$ 0,289 | US$ 0,0074 |
| txt | main | 63 | 0,75 | 0,96 | 0,83 | 1,00 | 1,00 | US$ 0,134 | US$ 0,0038 |
| txt | PR | 6 + 51 | **0,93** | **1,00** | **0,96** | 1,00 | 1,00 | US$ 0,271 | US$ 0,0077 |
| site real | main | 137 | 0,38 | 0,81 | 0,54 | 0,88 | 1,00 | US$ 0,072 | US$ 0,0040 |
| site real | PR | 29 + 104 | **0,56** | **1,00** | **0,76** | **1,00** | 1,00 | US$ 0,159 | US$ 0,0088 |
| txt UTF-16 | main | — | a ingestão **cai** (`string contains null byte`): o material não é lido | | | | | | |
| txt UTF-16 | PR | 6 + 51 | 0,93 | 1,00 | 0,96 | (só busca) | | | |

\* custo da rodada dividido pelas perguntas, com a resposta e o juiz juntos (o juiz também recebe os trechos). Gasto total
das rodadas: US$ 1,08 de um teto de US$ 2.

## Leitura

- **A pergunta de detalhe não piora, melhora.** No site real, as 3 perguntas que a main não achava entre os 12 primeiros
  trechos ("o treinamento online é ao vivo?", "e a Mia?", "quem cota o seguro na conversa de exemplo?") aparecem na
  posição 1 ou 2, e as duas respostas erradas da main ficam certas. Na main, "e a Mia?" respondia "não tenho detalhes
  sobre o que ela faz": o pedaço com o nome dela estava separado do pedaço que dizia o que ela faz. O trecho de item
  (a frase da lista, #2786) é o que acha a frase do meio: a busca acha o item e devolve a seção inteira.
- **Uma resposta virou errada no site sintético** ("fecha na hora do almoço?"): o mesmo trecho na posição 1 nos dois
  lados; no PR o modelo acrescentou "aos sábados, sem pausa", que não está no site, e o juiz recusou. É a oscilação da
  resposta e do juiz (#3583), não a leitura.
- **O custo por resposta quase dobra** (de ~US$ 0,004 para ~US$ 0,008, resposta e juiz juntos): cada trecho que vai ao
  prompt é a seção inteira (média de 224 a 384 caracteres no PR, contra 120 a 144 na main). É o mesmo efeito do DOCX e
  do MD do PR 2a. Em produção vai só a resposta, sem o juiz, então o aumento real por resposta é menor que o medido aqui.
- **6 trechos passam do corte do prompt** (`PromptBuilder::SNIPPET_MAX_CHARS`, 1.500): o maior tem 1.697. O fim deles
  (até 197 caracteres) não chega à resposta. O teto é o do `CortePorSecao` (1.600 mais o caminho), o mesmo do PDF e dos
  formatos do 2a: o desencontro entre os dois tetos vale para todos e fica para um PR próprio.
- **TXT UTF-16**: na main, a ingestão cai; no PR, a busca é idêntica à do mesmo arquivo em UTF-8.

## Comando

```bash
grep -m1 '^OPENAI_API_KEY=' <segredos> | cut -d= -f2- | TETO_USD=0.45 RESPOSTA=1 SAIDA=<fora do repo> \
  script/rag_placar/rodar.sh "link+site:http://127.0.0.1:<porta>/site.html:docs/audit/2026-10-31-rag-v2-f0/gabaritos/site.yml" \
  "txt:script/rag_placar/bases/txt.txt:docs/audit/2026-10-31-rag-v2-f0/gabaritos/txt.yml" \
  "link+real:http://127.0.0.1:<porta>/site-real.html:<gabarito do site real>"
```

Com `RAG_PLACAR_RUBY` (o Ruby do MacCluster), `RAG_PLACAR_BANCO=chatwoot_test_3618`, `POSTGRES_HOST/PORT` e `REDIS_URL`
dos serviços de teste. O banco foi apagado no fim da medida.
