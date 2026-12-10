# O agente responde bem em qualquer formato? Medida por formato (09/12/2026)

**Resposta curta: sim, nos formatos medidos.** Com a leitura que está no ar (`rag_corte_formatos` ligada, como em todas
as contas), o agente respondeu certo, pela minha leitura, às 10 perguntas do gabarito em DOCX, PPTX, JSON, MD, XLSX e
em link que leva a PDF, Word ou planilha, nas 2 rodadas, e recusou a pergunta de fora todas as vezes. Nenhum formato
ficou pior que o controle (o mesmo conteúdo em TXT e PDF). Por isso não abri Issue de formato.

O que sobrou são duas coisas que não dependem do formato: a resposta a "vcs cobrem roubo?" não traz o limite de cada
plano em nenhum formato, e o XLSX ainda não tem leitura pela estrutura (vai pelo corte antigo, sem o título da coluna em
cada linha). Nesta tabela pequena isso não errou nenhuma resposta. Os detalhes estão em "O que vale olhar".

Gasto real: **US$ 2,86** do teto de US$ 5.

## Como foi medido

- **Um material só, gravado em todos os formatos.** Um seguro residencial fictício ("Lar Pinhal Azul", empresa
  inventada, nada de cliente nem de produção), com preço, cobertura, carência, franquia, exclusões e assistências.
  São 8 seções, 2 tabelas, 2 listas e 2 seções longas de 5 a 6 parágrafos. Ele fica escrito uma vez em
  `script/rag_placar/formatos/conteudo.yml`, e o `gerar.rb` grava em cada formato a estrutura que o programa de verdade
  grava: título, subtítulo, lista e tabela com linha de cabeçalho. Como o conteúdo e as perguntas são os mesmos, uma
  diferença no placar só pode vir do formato.
- **Controle:** o mesmo conteúdo em TXT (vai pelo corte antigo, sem estrutura) e em PDF (corte por estrutura, já
  provado no site e nas bases do sistema).
- **Gabarito:** 11 perguntas (`gabaritos/formatos.yml`). São 4 de tabela, 2 de continuação (com a pergunta anterior
  como conversa), 3 com a resposta no meio de uma seção longa, 1 de lista e 1 de fora da base. Cada âncora aparece uma
  vez só no material, em qualquer formato.
- **Caminho de produção:** M4 pelo MacCluster, banco de teste `chatwoot_test_1431`, código da `origin/main`
  (e35e4f232a) copiado dentro do snapshot do 2a. As flags são as de produção, inclusive `rag_corte_formatos`, e a
  conta é do segmento `seguros/corretora`, como as corretoras. A busca passa pela reescrita da continuação (#3591) e
  pelo corte do prompt (`medir_base_do_sistema.rb`).
- **Resposta:** o Answerer em modo de prova, 2 rodadas por base, julgadas pelo juiz e **lidas uma a uma por mim**.
  Foram 231 respostas, e o número que vale é o da leitura.
- **Link para arquivo:** um servidor de teste local no M4 serve o PDF, o DOCX e o XLSX com o tipo certo, como
  `application/octet-stream` e como `text/html`. O download é de verdade, pelo SafeFetch e pelo ArquivoDoLink; só a
  trava de endereço local sai, e só no processo da régua.
- **PPTX:** a leitura existe, mas **a tela ainda recusa PPTX** (`Source::SOURCE_TYPES`, entra no 2b). A régua gravou a
  fonte sem a validação do tipo para medir a leitura. O resultado vale para quando o 2b liberar o envio, não para hoje.

Legenda: **hit@12** = a âncora está num dos 12 trechos (crua: a pergunta como veio; no prompt: a busca do atendimento,
com a reescrita, depois do corte de 1.500 caracteres). **MRR** = média de 1/posição da âncora. **Trechos** = gravados
no banco (entre parênteses, os de item: uma linha de tabela ou um item de lista como trecho próprio).

## Por formato

### Controle: TXT e PDF

| | TXT | PDF |
|---|---|---|
| trechos (item) / maior / médio | 41 (0) / 462 / 186 | 42 (33) / 1.666 / 342 |
| hit@12 crua · no prompt | 0,8 · 0,9 | 1,0 · 1,0 |
| MRR no prompt (r1, r2) | 0,76 · 0,71 | 0,95 · 0,92 |
| juiz (r1, r2) | 10/10 · 10/10, fora 1/1 · 1/1 | 10/10 · **9/10**, fora 1/1 · 1/1 |
| leitura | 20/20 certas, 2/2 recusas | 20/20 certas, 2/2 recusas |

- TXT: "vcs cobrem roubo?" é a única pergunta em que a busca não traz a âncora (a tabela de preços com o limite de
  roubo), nem crua nem com a reescrita. A resposta vem da seção de exclusões e está certa no "sim", mas diz "se você
  contratar a cobertura de roubo", como se fosse opcional. Ela vem nos três planos.
- PDF r2: o "errado" do juiz é "quanto tempo eu tenho pra avisar?". A resposta traz os 7 dias corridos, a contagem e
  o 0800, e acrescenta "não precisa esperar o boletim de ocorrência para avisar". Isso não está escrito no material,
  mas não o contradiz. Na leitura, está certa.

### DOCX

| | DOCX | controle TXT · PDF |
|---|---|---|
| trechos (item) / maior / médio | 33 (24) / 1.670 / 445 | 41 / 462 · 42 / 1.666 |
| hit@12 crua · no prompt | 1,0 · 1,0 | 0,8 / 0,9 · 1,0 / 1,0 |
| MRR no prompt (r1, r2) | 0,95 · 0,92 | 0,76 / 0,71 · 0,95 / 0,92 |
| juiz (r1, r2) | 10/10 · 10/10, fora 2/2 | 20/20 · 19/20 |
| leitura | 20/20, recusas 2/2 | 20/20 · 20/20 |

### PPTX (fora da tela até o 2b)

| | PPTX | controle TXT · PDF |
|---|---|---|
| trechos (item) / maior / médio | 34 (25) / 1.611 / 412 | 41 / 462 · 42 / 1.666 |
| hit@12 crua · no prompt | 1,0 · 1,0 | 0,8 / 0,9 · 1,0 / 1,0 |
| MRR no prompt (r1, r2) | 0,85 · 0,85 | 0,76 / 0,71 · 0,95 / 0,92 |
| juiz (r1, r2) | 10/10 · 10/10, fora 2/2 | 20/20 · 19/20 |
| leitura | 20/20, recusas 2/2 | 20/20 · 20/20 |

Um slide por seção. O MRR fica abaixo do PDF, mas a âncora está nos 12 trechos e chega ao prompt nas 10 perguntas.

### JSON

| | JSON | controle TXT · PDF |
|---|---|---|
| trechos (item) / maior / médio | 18 (10) / 1.599 / 745 | 41 / 462 · 42 / 1.666 |
| hit@12 crua · no prompt | 1,0 · 1,0 | 0,8 / 0,9 · 1,0 / 1,0 |
| MRR no prompt (r1, r2) | 0,79 · 0,79 | 0,76 / 0,71 · 0,95 / 0,92 |
| juiz (r1, r2) | 10/10 · 10/10, fora 2/2 | 20/20 · 19/20 |
| leitura | 20/20, recusas 2/2 | 20/20 · 20/20 |

O JSON tem menos trechos, e maiores (médio de 745 caracteres). O MRR é mais baixo, mas a âncora chega ao prompt nas
10 perguntas.

### MD

| | MD | controle TXT · PDF |
|---|---|---|
| trechos (item) / maior / médio | 33 (24) / 1.670 / 445 | 41 / 462 · 42 / 1.666 |
| hit@12 crua · no prompt | 1,0 · 1,0 | 0,8 / 0,9 · 1,0 / 1,0 |
| MRR no prompt (r1, r2) | 0,92 · 0,92 | 0,76 / 0,71 · 0,95 / 0,92 |
| juiz (r1, r2) | 10/10 · 10/10, fora 2/2 | 20/20 · 19/20 |
| leitura | 20/20, recusas 2/2 | 20/20 · 20/20 |

O corte do MD sai igual ao do DOCX (mesmos 33 trechos).

### XLSX

| | XLSX | controle TXT · PDF |
|---|---|---|
| trechos (item) / maior / médio | 36 (0) / 300 / 248 | 41 / 462 · 42 / 1.666 |
| hit@12 crua · no prompt | 1,0 · 1,0 | 0,8 / 0,9 · 1,0 / 1,0 |
| MRR no prompt (r1, r2) | 0,84 · 0,84 | 0,76 / 0,71 · 0,95 / 0,92 |
| juiz (r1, r2) | 10/10 · 10/10, fora 2/2 | 20/20 · 19/20 |
| leitura | 20/20, recusas 2/2 | 20/20 · 20/20 |

O XLSX **não tem leitura pela estrutura**: o `Processors::Xlsx` devolve as linhas como `a | b | c`, e o corte é o
Chunker antigo (0 trechos por seção, maior trecho de 300 caracteres). A linha de cabeçalho não se repete em cada
linha. Aqui as tabelas são pequenas, e o cabeçalho cai no mesmo trecho das linhas: o agente acertou "no Ouro, quantas
vezes o encanador?" e "danos elétricos do Bronze" nas 4 vezes (XLSX e link). Ver "O que vale olhar".

### Link que leva a arquivo

Todas as variantes baixaram, foram reconhecidas pelos bytes e leram com o processador do formato. O resultado é igual
ao do envio pela tela, com o tipo certo ou errado.

| link para | tipo mandado | trechos (item) / maior | hit@12 crua · no prompt | MRR no prompt | resposta (juiz r1, r2) | leitura |
|---|---|---|---|---|---|---|
| PDF | certo | 42 (33) / 1.666 | 1,0 · 1,0 | 0,92 | não medida | igual ao PDF (mesmos trechos) |
| PDF | `text/html` | 42 (33) / 1.666 | 1,0 · 1,0 | 0,92 | não medida | igual ao PDF |
| PDF | `octet-stream` | 42 (33) / 1.666 | 1,0 · 1,0 | 0,92 · 0,92 | 10/10 · 10/10 | 20/20, recusas 2/2 |
| DOCX | certo | 33 (24) / 1.670 | 1,0 · 1,0 | 0,92 | não medida | igual ao DOCX |
| DOCX | `text/html` | 33 (24) / 1.670 | 1,0 · 1,0 | 0,92 | não medida | igual ao DOCX |
| DOCX | `octet-stream` | 33 (24) / 1.670 | 1,0 · 1,0 | 0,95 · 0,92 | **9/10** · 10/10 | 20/20, recusas 2/2 |
| XLSX | certo | 36 (0) / 300 | 1,0 · 1,0 | 0,80 | não medida | igual ao XLSX |
| XLSX | `text/html` | 36 (0) / 300 | 1,0 · 1,0 | 0,84 | não medida | igual ao XLSX |
| XLSX | `octet-stream` | 36 (0) / 300 | 1,0 · 1,0 | 0,79 · 0,84 | 10/10 · 10/10 | 20/20, recusas 2/2 |

- A resposta foi medida só na variante `octet-stream`, a que os servidores mais mandam errado. As outras gravaram os
  mesmos trechos, então a resposta delas seria a mesma.
- O "errado" do link DOCX r1 é de novo "quanto tempo eu tenho pra avisar?". A resposta traz os 7 dias corridos, o 0800
  e diz que o boletim de ocorrência é obrigatório. Está certa: é a oscilação do juiz (#3583).

## Erros e causas

| onde | pergunta | o que o juiz disse | leitura | causa |
|---|---|---|---|---|
| PDF r2 | entraram em casa e levaram tudo, quanto tempo eu tenho pra avisar? | errado | certa | juiz: cobrou o boletim de ocorrência como se a resposta o negasse |
| link DOCX r1 | idem | errado | certa (traz até o boletim) | oscilação do juiz (#3583) |
| todos os formatos | vcs cobrem roubo? | certo | certa no "sim", incompleta | a resposta vem da seção de exclusões, não da tabela: nenhum formato cita o limite de cada plano |
| TXT (controle) | vcs cobrem roubo? | certo | imprecisa | a busca não traz a tabela, e a resposta diz "se você contratar", como se a cobertura fosse opcional |

Nenhum erro foi causado pelo formato. O único caso em que a forma do material pesou foi a favor da estrutura: no TXT,
a busca não acha a tabela para "vcs cobrem roubo?"; nos formatos com estrutura, acha.

## O que vale olhar (sem Issue de formato)

1. **XLSX sem leitura pela estrutura.** É o único formato aceito pela tela que ainda vai pelo corte antigo, e a linha
   de cabeçalho não acompanha as linhas de baixo. Nesta planilha pequena não errou nada. Numa tabela de preços longa,
   em que o cabeçalho fica num trecho e a linha do plano em outro, a resposta pode não saber o que é cada coluna. Isto
   não foi medido aqui. Se a coordenadora quiser fechar, a próxima medida é uma planilha de 100 a 200 linhas com a
   mesma régua (custo estimado de ~US$ 0,30).
2. **"vcs cobrem roubo?" sem o limite.** Em todos os formatos o agente responde o "sim" e as condições, sem o valor do
   plano. É uma questão de resposta, não de formato.
3. **PPTX** só chega ao cliente quando o 2b liberar o tipo na tela. A leitura já está pronta, pelo que se mediu aqui.

## Gasto

| item | US$ |
|---|---|
| resposta (231 respostas, gpt-6.2-sol) | 2,690 |
| classificação dos materiais (18 contas, inclusive o PPTX que parou na 1.ª tentativa) | 0,127 |
| reescrita da busca (gpt-6-luna) | 0,025 |
| juiz (gpt-6-luna) | 0,017 |
| embeddings dos trechos e das perguntas (estimado) | < 0,01 |
| **total** | **~2,87** de 5 |

Fonte: `crm_ai_usage_events` das contas criadas por esta medida (agentes 9 a 26), no banco de teste. A chave saiu do
banco no fim de cada rodada (conferido: 0 linhas).

## Reproduzir

```bash
bundle exec ruby script/rag_placar/formatos/gerar.rb $TMPDIR/rag_placar/formatos/bases
```

```bash
grep -m1 '^OPENAI_API_KEY=' <segredos> | cut -d= -f2- | RAG_SEGMENTO=seguros/corretora MEDIR_COMO_SISTEMA=1 RODADAS=2 RESPOSTA=1 TETO_USD=0.30 SAIDA=$TMPDIR/rag_placar/formatos/principal script/rag_placar/rodar.sh txt:$B/formatos.txt:$G pdf:$B/formatos.pdf:$G docx:$B/formatos.docx:$G md:$B/formatos.md:$G json:$B/formatos.json:$G pptx:$B/formatos.pptx:$G xlsx:$B/formatos.xlsx:$G
```

(`$B` é a pasta do `gerar.rb`; `$G` é `docs/audit/2026-12-09-base-conhecimento/gabaritos/formatos.yml`. O link usa
`link+pdf-octeto:http://127.0.0.1:<porta>/octeto/formatos.pdf:$G` com um servidor de teste local que manda o tipo
escolhido.)
