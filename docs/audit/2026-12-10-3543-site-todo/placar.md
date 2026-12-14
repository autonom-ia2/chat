# Placar — ler o site todo na base (#3543)

10/12/2026, no M4, dentro da vaga da demo. Teto de US$ 1,00 aprovado pelo Rodrigo, passado pela coordenadora.

## Base

Base sintética, sem conta nem texto de cliente: a "Doceria Flor de Laranjeira", com 9 páginas em
`script/rag_placar/bases/site-todo/`, servidas em `http://127.0.0.1:<porta>/` por um servidor local de teste.
- O sitemap foi gerado de `sitemap.modelo.xml`.
- A política de troca está só no sitemap, e há um post no `/blog`.

O gabarito (`gabarito.yml`) tem 26 perguntas: 22 com resposta numa página interna ou na inicial e 4 fora da base.

## Resultado

| | `rag_site_todo` desligada (hoje) | `rag_site_todo` ligada |
|---|---|---|
| Páginas lidas | 1 (a colada) | 9 |
| Trechos / entradas | 3 / 3 | 15 / 21 |
| Hit@1 | 13,6% | 90,9% |
| Hit@5 | 13,6% | 100% |
| MRR | 0,136 | 0,955 |
| Acerto da resposta (juiz) | 13,6% | 100% |
| De onde veio certo | 13,6% | 100% |
| Recusa certa nas 4 de fora | 100% | 100% |

As duas rodadas rodaram no mesmo código (head `9c246fa036`). A única diferença foi `RAG_FLAGS=rag_site_todo`, com as
flags de produção de `ingerir.rb` nas duas.

O log do servidor de teste, na rodada com a flag ligada, mostra a ordem dos pedidos:
- a página colada;
- `/sitemap.xml` (o robots.txt não foi pedido, porque o sitemap já existia);
- as 8 páginas, uma por segundo, inclusive a que só aparece no sitemap e o post do blog.

## Custo real

Somado de `crm_ai_usage_events` no banco da régua:

| Rodada | Classificação | Respostas (26) | Juiz | Total |
|---|---|---|---|---|
| Desligada | US$ 0,0023 | US$ 0,0677 | US$ 0,0009 | US$ 0,0709 |
| Ligada | US$ 0,0046 | US$ 0,1108 | US$ 0,0010 | US$ 0,1164 |
| **Total** | | | | **US$ 0,19** |

Os embeddings não entram nessa tabela. São 21 entradas curtas mais 26 buscas, com custo desprezível. Em produção, o
custo a mais por site é o embedding das páginas extras, mais a resposta com trechos melhores.

## Como rodou

- Com `RAG_PLACAR_RUBY` (o Ruby do MacCluster), `RAG_PLACAR_BANCO=chatwoot_test_3543`, `POSTGRES_HOST/PORT`, `REDIS_URL`,
  `TETO_USD=0.45` por rodada e `RESPOSTA=1`.
- A chave foi passada pelo stdin do `maccluster exec`.
- O `ambiente.sh` da cópia do snapshot ganhou no `GEM_PATH` a pasta de gems da demo: o Ruby compartilhado não tem as
  gems novas do `Gemfile.lock`.
- A chave foi apagada no fim de cada rodada (conferido: 0 linhas), e o banco `chatwoot_test_3543` foi apagado depois.
- O servidor local e as saídas em `/tmp` também foram apagados.

O `ingerir.rb` chama o `Ingestor` direto, sem o `mark_ready!`. Por isso o `metadata['site']` não fica gravado no banco
da régua, mas os trechos ficam. A gravação do `site` é coberta pelos specs do `Processors::Site`.
