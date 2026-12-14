# PR 2a (#3545, Issue #3536) — rodada da revisão final (09/12/2026)

A revisão final (/code-review e Codex adversarial) no head `896d368f5c` bloqueou o PR. Esta rodada conserta tudo num
push só. Nenhuma chamada paga: o placar não roda de novo, porque os blocos e os trechos do material medido (docx, json,
md) ficaram idênticos aos do head anterior (conferido abaixo).

## O que mudou

| Achado | Conserto |
|---|---|
| ALTO 1 — o processor multiplicava o texto antes do orçamento (JSON: a chave em cada campo; MD: o endereço em cada link) | Os blocos gastam o orçamento enquanto montam (`Base#entregar_blocos(referencia:)` + `#gastar!`), o mesmo do corte para o texto devolvido (`CortePorSecao.orcamento_para`). Passou, nenhum bloco (Chunker + log `blocos_acima_do_orcamento`). O caminho de chaves do JSON acima de 120 caracteres entra uma vez no item; o endereço do link acima de 300 fica fora (o texto de antes já o tirava). |
| ALTO 2 — o corte conferia o orçamento só depois da seção inteira, e buscava o pai de cada item em todos os trechos da seção | O orçamento é conferido trecho a trecho (`CortePorSecao#gastar!`). O pai do item sai do que o corte já sabe (`CortePorSecao::PaiDoItem`): procura só nos pedaços do parágrafo do item, a partir de onde estava o anterior. Vale para o PDF. |
| MÉDIO 3 — tabela só com cabeçalho e coluna toda vazia perdiam o título | A tabela sem corpo vira parágrafo com os títulos; o título da coluna sem valor em fileira nenhuma entra uma vez, na primeira linha. |
| MÉDIO 4 — célula mesclada na vertical só na primeira fileira | DOCX (`w:vMerge`) e PPTX (`a:tc vMerge`) repetem o valor de cima. |
| MÉDIO 5 — `w:tblHeader w:val="0"` contava como ligado | Respeita 0/false/off, como o negrito. |
| BAIXO 6 — PPTX lia cada slide duas vezes | Com a flag, o texto de cada slide sai do mesmo XML dos blocos; o slide que os blocos não leram é lido para o texto. |
| BAIXO 7 — `rodar.sh` ainda lia a chave do ambiente | Só pela entrada padrão; README diz que a chave fica no WAL do banco de teste até o `dropdb`. |
| BAIXO 8 — cópia da `agente_de_voz` do #3533 em `features.yml` | Só registrado: no merge de quem entrar depois fica uma só (o spec segura). |

## Provas (fora do Rails, código do head anterior × deste)

Script em scratchpad, com o código de `app/services` carregado pelo Zeitwerk; sem banco, sem rspec, sem IA.

| Entrada hostil | Antes (Codex) | Agora |
|---|---|---|
| JSON, chave de 100 mil caracteres × 10 mil campos (219 KB) | ~1 GB antes do corte | 1 bloco, 209 mil caracteres, 0,02 s |
| JSON, chave de 110 × 30 mil campos (379 KB) | ~3,5 milhões (estimado) | sem blocos (orçamento), 0,06 s |
| MD, 10 mil links para um endereço de 100 mil | expansão pela URL | 70 mil caracteres |
| MD, tabela de 1.000 fileiras, título de coluna de 120 | 1.000 buscas de pai na seção | 1.084 trechos, pai achado no pedaço do parágrafo |
| DOCX, célula de 100 mil mesclada em 2.000 fileiras | — | sem blocos (orçamento), 0,29 s |

Memória máxima do processo com todas as entradas acima: 161 MB.

Sem regressão no material normal (bases do placar: docx, json, md; uma apresentação com ordem própria, notas, rodapé e
tabela; uma de 5.000 slides; o glossário em PDF; e tabelas e listas longas sintéticas):

- texto devolvido idêntico, com a flag ligada e desligada, em todos;
- blocos idênticos, salvo a tabela com célula mesclada na vertical (o conserto do MÉDIO 4);
- trechos do corte idênticos, inclusive o `trecho_da_secao` de cada item (400 fileiras, 256 itens de lista, 120 itens
  longos), e no PDF;
- PPTX de 5.000 slides: 1,98 s, antes 2,97 s.

## Validação

- `bundle exec rubocop` nos 18 arquivos Ruby tocados: sem ofensas.
- Specs novos (um por ALTO, um por MÉDIO) conferidos pelo mesmo script contra o código antigo e o novo; a suíte roda
  na CI.

## Rodada 2 do Codex (127f2d01a5)

| Achado | Conserto | Prova |
|---|---|---|
| ALTO: cabeçalho DOCX com gridSpan copiava a célula por coluna antes do teto | `titulos_das_colunas` confere o tamanho antes de juntar e reaproveita a mesma string; título longo decide "sem rótulos" antes de expandir | célula de 8 MB × 63 colunas: +103 MB (antes +563 MB), mesmo texto |
| MÉDIO (regressão no PDF): item repetido prendia o cursor do `PaiDoItem` | `PaiDoItem` volta à regra do 896d368f5c (1º trecho da seção com o item inteiro), com uma busca `byteindex` no texto da seção e memo por item | trechos **e `trecho_da_secao`** idênticos ao 896d368f5c em docx/json/md/pptx, PDF do glossário, tabelas de 1.000 e 20.000 fileiras e nas duas sondas (160 fileiras repetidas + 1; 170 itens repetidos + 1) |
| MÉDIO: notas do 1º slide do PPTX estouravam o orçamento parcial | orçamento nasce do máximo previsto da apresentação inteira (XML de cada slide + margem), trocado pelo lido slide a slide | slide 10 + notas 200.001 + slide 20k: blocos com as notas, texto igual ao da flag desligada |

Specs novos: um por achado (docx_blocos, corte_por_secao, pptx_blocos). Rubocop limpo nos arquivos alterados. Placar pago não rodou: o corte do material medido não mudou.
