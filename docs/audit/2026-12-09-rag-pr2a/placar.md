# PR 2a (#3536) — placar pago, 09/12/2026

Bases sintéticas da F0 (`script/rag_placar/bases/`), M4 (MacCluster), banco `chatwoot_test_1431`. O mesmo código
(head 9ee16743c8, com os consertos da revisão) em duas rodadas: **flag desligada**, que nesses três formatos é a leitura
da main (o texto devolvido não muda e o corte por seção só entra com blocos), e **flag ligada**
(`RAG_FLAGS=rag_corte_formatos`). Chave pelo stdin do `maccluster exec`, apagada no fim de cada rodada (conferido: 0
linhas). O PPTX não entra: só é aceito como material da base no 2b.

## Busca (todas as perguntas)

As âncoras do gabarito da F0 para JSON (19 perguntas) e para três fileiras de tabela do DOCX estavam escritas no
formato do texto antigo (`duracao_min 50 | preco 180`, `Gestante | terças e quintas`), que o bloco novo escreve como
`duracao_min: 50 | preco: 180` e `Turma: Gestante | Dias: terças e quintas`. Com o gabarito antigo, a flag ligada
parecia derrubar o JSON (MRR 0,29) só porque a âncora não casava mais. Os gabaritos em `gabaritos/` desta pasta
aceitam os dois formatos (a âncora antiga continua); a rodada da flag desligada dá exatamente os mesmos números com
eles e com os da F0. O MD usa o gabarito da F0, sem mudança.

| base | perguntas (respondíveis) | hit@1 | hit@5 | hit@12 | MRR |
|---|---|---|---|---|---|
| docx | 35 (28) | 0,679 → **0,786** | 0,929 → **0,964** | 1,000 → 1,000 | 0,812 → **0,872** |
| md | 39 (32) | 0,688 → **0,906** | 0,875 → **1,000** | 0,875 → **1,000** | 0,773 → **0,953** |
| json | 35 (28) | 0,750 → **0,857** | 0,929 → **0,964** | 0,964 → **1,000** | 0,835 → **0,906** |

Fora da base: nas duas rodadas, nenhuma pergunta de fora voltou sem trecho (`fora_sem_trecho` 0,0), como antes; o teto
de distância do Retriever (0,75) não corta nas bases sintéticas.

## Resposta e juiz (parcial)

O teto de US$ 0,25 por base parou a resposta antes do fim nas duas rodadas, sempre nas primeiras perguntas da lista
(nenhuma pergunta de fora chegou a ser respondida). Acerto do juiz nas respondidas:

| base | flag desligada | flag ligada |
|---|---|---|
| docx | 1,00 (13) | 1,00 (15) |
| md | 0,96 (24) | 1,00 (17) |
| json | 1,00 (21) | 1,00 (13) |

O `de_onde_veio` do JSON com a flag ligada (0,23) usa as mesmas âncoras e foi medido com o gabarito antigo: é o mesmo
efeito da busca, não uma resposta pior (acerto 1,00).

## Gasto

US$ 0,98 do teto de US$ 1,40 (eventos `crm_ai_usage_events` das duas rodadas: resposta US$ 0,930, classificação da base
US$ 0,045, juiz US$ 0,005), mais o embedding das bases, das perguntas e da busca refeita, abaixo de US$ 0,01.
