# PR 2a (#3536): medida sem IA dos formatos por estrutura

Refs #1431, #3536. Data: 09/12/2026. Custo: zero (sem chamada paga, sem banco, sem produção).

## O que foi medido

O corte de hoje (Chunker sobre o texto do leitor) contra o corte pela estrutura (CortePorSecao sobre os blocos que o
leitor passa a entregar com a flag `rag_corte_por_estrutura`), nas bases sintéticas do placar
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
