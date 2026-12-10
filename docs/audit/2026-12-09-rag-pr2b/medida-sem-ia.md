# PR 2b (#3536) — medida sem IA, 09/12/2026

`script/rag_placar/medida_sem_ia.rb` no head do PR, Ruby 3.4.13, sem banco e sem chave: o corte de antes (Chunker sobre
o texto, que é o que a flag desligada faz) contra o corte pela estrutura (CortePorSecao sobre os blocos, flag
`rag_corte_formatos` ligada). Só trechos de seção contam no tamanho; "repetidos" são trechos de seção com o mesmo texto.

Bases: as sintéticas `xlsx.xlsx` (F0), `csv.csv` e `pptx.pptx` (novas, `gerar_bases_2b.rb`) e a planilha real e pública
`xlsx-real` (`baixar_reais.sh`, 126 mil caracteres, tabela de preços de obra com formulários de composição de custo).

## Fileiras por trecho (`RAG_LINHAS_POR_TRECHO`)

| base | antes (Chunker) | N=1 | N=5 | N=10 | N=20 |
|---|---|---|---|---|---|
| xlsx | 81 trechos, média 96 | 81, média 157 | 21, média 559 | 15, média 775 | 14, média 829 |
| xlsx-real | 1.811, média 67, 698 repetidos | 1.333, média 189, 315 rep. | 731, média 300, 250 rep. | 671, média 323, 250 rep. | 658, média 328, 250 rep. |
| csv | 42, média 52 | 38, média 148 | 13, média 321 | 10, média 402 | 9, média 439 |

Esta tabela é de antes de a fileira virar trecho de item e de a tabela de uma fileira perder o retrato (ver
`placar.md`). No head, com grupos de 5: xlsx 21 trechos de seção e 76 de item; xlsx-real 651 e 1.056; csv 13 e 33;
todas as âncoras dos gabaritos ainda em algum trecho.

O PPTX não depende de N: 18 trechos (média 122) antes; 5 de seção (média 585) e 10 de item depois.

- Com N=1 cada fileira vira um trecho, com o caminho (documento › aba › título da tabela) repetido em cada um: o trecho
  fica pequeno e a pergunta que pede mais de uma linha ("qual o mais barato") precisa de muitos trechos.
- De 10 para 20 quase nada muda: o teto de tamanho do trecho (1.600 caracteres) fecha o grupo antes das 20 fileiras nas
  tabelas largas.
- Os 250 repetidos da planilha real são formulários de composição de custo iguais em abas diferentes (o mesmo modelo
  preenchido para cada serviço); antes eram 698.

## O que muda para quem pergunta

- Cada valor sai com a coluna dele: `Serviço: Banho | Porte: Pequeno | Preço (R$): 45,00` no lugar de
  `Banho | Pequeno | 45,00`.
- O número sai como a planilha o guarda: `406.21` (antes `406.21000000000004`), `71.83%` (antes `0.7183`), a data em
  `31/01/2026` (antes `2026-01-31`).
- O CSV do Excel em português (ponto e vírgula, vírgula decimal, Windows-1252) é lido pelas colunas certas: a primeira
  versão desta regra escolhia a vírgula, porque a vírgula decimal divide toda linha com preço sempre do mesmo jeito.
- No PPTX as notas do apresentador entram (antes, nada das notas era lido).
