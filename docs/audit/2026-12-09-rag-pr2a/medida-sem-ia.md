# PR 2a (#3536): medida sem IA dos formatos por estrutura

Refs #1431, #3536. Data: 09/12/2026. Custo: zero (sem chamada paga, sem banco, sem produção).

## O que foi medido

O corte de hoje (Chunker sobre o texto do leitor) contra o corte pela estrutura (CortePorSecao sobre os blocos que o
leitor passa a entregar com a flag `rag_corte_formatos`), nas bases sintéticas do placar
(`script/rag_placar/bases/`). Mesmo commit, flag desligada (antes) e ligada (depois).

```bash
bundle exec ruby script/rag_placar/medida_sem_ia.rb "$PWD" docx:docx.docx md:md.md json:json.json
```

Rodado com o Ruby 3.4.13 do MacCluster no M2 (`/Users/Shared/maccluster-tools/ruby-3.4.13`), `bundle check` em dia.

## Resultado

| base | lado | trechos de seção | trechos de item | médio | mín | máx | repetidos |
|---|---|---|---|---|---|---|---|
| docx (7.444 car.) | antes | 11 | 0 | 802 | 258 | 900 | 0 |
| | depois | 16 | 25 | 574 | 321 | 1.008 | 0 |
| md (6.577 car.) | antes | 62 | 0 | 104 | 20 | 247 | 0 |
| | depois | 17 | 20 | 450 | 224 | 729 | 0 |
| json (10.588 car.) | antes | 55 | 0 | 197 | 90 | 300 | 0 |
| | depois | 13 | 51 | 805 | 98 | 1.505 | 0 |

## Leitura

- **DOCX.** Antes, nenhum trecho sabia em que título estava (o leitor devolvia texto corrido). Depois, cada trecho
  leva o caminho de títulos, e cada fileira de tabela e cada item de lista longa vira um trecho próprio.
- **MD.** Antes, 62 trechos de ~100 caracteres (o Chunker cortava em cada linha de título e de lista). Depois, 17
  seções inteiras e 20 itens.
- **JSON.** Antes, uma linha por campo, sem a chave de cima. Depois, cada objeto vira uma seção com o caminho das chaves
  (`planos › ouro`), e os campos simples viram itens.
- **PPTX.** Sem base sintética nem gabarito ainda: entra no 2b, junto do aceite do PPTX.
- O estilo Título do Word (nível 0) põe o nome longo do documento no caminho de todo trecho. Mantido igual ao PDF; o
  placar pago mostra se atrapalha.

Tamanho não é acerto. O acerto (o agente achar e responder certo) só o placar pago mede, com teto aprovado de
US$ 1,40 para este PR, ainda não rodado.

## Bases dos contratados (pedido da coordenadora, 09/12)

As 6 bases em `app/services/autonomia/agents/contratados/*/base/*.md`. Em produção elas **não passam pelo leitor de
MD**: a semeadura (`Contratados::Base#blocos`) faz um trecho por bloco `### ` (a cláusula inteira), sem Chunker e sem
`CortePorSecao`. A comparação abaixo tem três lados: o que roda hoje (um trecho por `###`), o Chunker que um upload do
mesmo arquivo receberia e o corte por estrutura deste PR.

| base | hoje (`###`) | médio | máx | > 4.000 car. | Chunker (upload) | corte novo (seção + item) |
|---|---|---|---|---|---|---|
| justos/como_funciona (22 mil car.) | 24 | 903 | 1.446 | 0 | 71 | 24 + 130 |
| justos/condicoes_gerais (242 mil) | 95 | 2.544 | 5.560 | 21 | 1.803 (47 repetidos) | 225 + 1.202 |
| justos/material_de_venda (14 mil) | 13 | 1.058 | 1.921 | 0 | 113 | 14 + 81 |
| universal/condicoes_gerais (410 mil) | 423 | 971 | 5.919 | 20 | 3.667 (768 repetidos) | 420 + 1.971 |
| universal/folheto_de_produtos (23 mil) | 12 | 1.938 | 2.005 | 0 | 457 (271 repetidos) | 24 + 258 |
| universal/material_de_venda (40 mil) | 45 | 884 | 2.487 | 0 | 339 | 49 + 191 |

```bash
bundle exec ruby script/rag_placar/medida_sem_ia.rb "$PWD" md:$PWD/app/services/autonomia/agents/contratados/seguro_auto_justos/base/condicoes_gerais.md
```

- Hoje, 41 cláusulas passam de 4.000 caracteres (a maior com 5.919). Elas vão inteiras para um embedding só, e o
  item de lista dentro delas não é achado sozinho.
- O corte novo divide a cláusula longa em seções de até ~1.600 caracteres com o caminho, e cada item vira trecho de
  busca. Não há repetidos.
- A semeadura não grava `metadata.chunk_count` (a tela e o peso do Revisor leem a chave). Gravar sai deste PR: o
  `chunk_count` também pesa no `Reviewer.overall_confidence`, e a base do contratado (sem nota de qualidade) derrubaria a
  confiança do agente que tem material do cliente. Vai em PR próprio, com a decisão de como a base do contratado entra
  nessa conta.
