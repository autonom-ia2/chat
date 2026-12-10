# PR 2c (#3618): medida sem IA, site e TXT pela estrutura

10/12/2026. Sem banco, sem chave, custo zero: os leitores e o corte carregados direto (Ruby 3.4.13 do MacCluster), com a
flag desligada (o corte de hoje, `Chunker` sobre o texto) e ligada (blocos → `CortePorSecao`). Contamos só os trechos
de seção (os de item servem para a busca achar e devolvem a seção). Nenhum texto das bases vai para este relatório.

- **site real**: a página da conta 24 (material 42) salva em 09/12, a mesma da conferência que achou os 14 grudados
  e os 125 títulos repetidos (`side-notes .../pr2c-site-achados-pos-pr1.md`).
- **site, txt**: as bases sintéticas `script/rag_placar/bases/site.html` e `txt.txt`.
- **txt UTF-16**: o mesmo `txt.txt` gravado em UTF-16LE com a marca (o "Unicode" do Bloco de Notas) e sem ela.

| base | lado | trechos de seção | de item | médio | maior | começo repetido | com grude* |
|---|---|---|---|---|---|---|---|
| site real | main | 137 | 0 | 130 | 700 | **125** (40x "Quer um produto pronto?") | 57 |
| site real | PR | **29** | 104 | 591 | 1.697 | **5** (o caminho de um trecho longo em 3 partes) | 14 |
| site | main | 41 | 0 | 144 | 309 | 0 | 4 |
| site | PR | 15 | 9 | 499 | 1.502 | 0 | 3 |
| txt | main | 63 | 0 | 120 | 349 | 2 | 1 |
| txt | PR | 6 | 51 | 1.446 | 1.605 | 6 (o nome do documento) | 1 |
| txt UTF-16 | main | 21 | 0 | 848 | 899 | 0 | — (texto ilegível: 15.456 caracteres para 7.727) |
| txt UTF-16 | PR | igual ao txt em UTF-8 | | | | | |

\* "com grude" conta letra minúscula ou pontuação de fim colada numa maiúscula. Inclui nomes como "WhatsApp" e "TechVillage",
que são legítimos: o número só vale para comparar main e PR. Os grudados de verdade da conferência ("esfria.A mensagem",
"empresaNão sabe") saem todos; sobra um, `<b>Nome</b>Texto` (o elemento seguido de texto sem espaço), que não dá para
separar sem partir `<b>R$</b>50`.

## Leitura

- O título repetido some: a seção curta do site vira um trecho só, com o caminho uma vez no começo. A seção pequena se
  junta à irmã seguinte com o próprio título dentro do texto (regra do corte, #2786), em vez de virar um pedaço sozinho.
- O trecho de seção fica maior (média 591 contra 130 no site real) e a soma é a mesma (17,2 mil contra 17,9 mil
  caracteres). A resposta passa a receber a seção inteira em vez do pedaço: o custo de prompt por resposta sobe, como no
  DOCX e no MD do 2a. O placar mede se a resposta melhora.
- TXT sem linha em branco: o parágrafo maior que um trecho vai linha por linha, e o corte divide entre linhas.
- Tempo: uma página com 20 mil elementos irmãos é lida em 0,16 s, e uma com 100 mil itens dentro de 200 níveis de
  `<div>`, em 1,3 s. A primeira versão, com XPath, levava 7 s para 8 mil irmãos e 2 min para 32 mil; a revisão pegou
  antes do push.

## Comando

```bash
ruby mede-2c.rb <worktree> link:<site-real.html> link:script/rag_placar/bases/site.html txt:script/rag_placar/bases/txt.txt txt:<txt-utf16.txt>
```

(o script fica no scratchpad da sessão: carrega `app/services` pelo Zeitwerk, com o SafeFetch e a conta falsos, como o
`script/rag_placar/medida_sem_ia.rb`.)
