# Régua do RAG (#1431)

Mede o quanto o agente acha e responde certo em cada formato de material. Roda só no banco local de teste
(`chatwoot_test_1431`), nunca em produção. O que ela mede e a linha de base estão em
`docs/audit/2026-10-31-rag-v2-f0/linha-de-base-formatos.md`; o desenho da F1, em
`docs/audit/2026-11-08-rag-v2-f1/desenho-f1.md`.

## Peças

| arquivo | o que faz |
|---|---|
| `ambiente.sh` | `schema` cria o banco próprio e carrega o schema; `runner` e `rake` rodam no ambiente da régua |
| `ingerir.rb` | cria conta e agente novos e ingere um material pela pipeline real; imprime o id do agente |
| `rodar.sh` | grava a chave só no banco local, ingere cada base, roda o placar e apaga a chave no fim |
| `baixar_reais.sh` | baixa os documentos reais e públicos para fora do repo |
| `gerar_bases_2b.rb` | gera as bases sintéticas `csv.csv` e `pptx.pptx` (#3536) |
| `bases/` | as bases sintéticas: empresas fictícias, sem nenhum dado real |

Perguntas e gabaritos: `docs/audit/2026-10-31-rag-v2-f0/gabaritos/`.

## Uma rodada

```bash
script/rag_placar/ambiente.sh schema
```

```bash
TETO_USD=0.30 RESPOSTA=1 SAIDA=$TMPDIR/rag_placar/saida script/rag_placar/rodar.sh \
  json:script/rag_placar/bases/json.json:docs/audit/2026-10-31-rag-v2-f0/gabaritos/json.yml
```

- **Flags de produção.** A conta da rodada nasce com as flags de RAG e da resposta que valem nas contas ativas
  (`FLAGS_DE_PRODUCAO` em `ingerir.rb`, hoje `rag_busca_hibrida`, `rag_corte_por_estrutura`,
  `agente_material_primeiro`, `agente_usa_o_trecho` e `rag_corte_formatos`; as duas do meio ligadas em todas as contas
  ativas pela regra de 07/11, depois do deploy, e a última em todas as contas desde 09/12/2026). Para medir o "antes" de uma delas, rode num commit anterior. Sem a busca híbrida, a busca
  ordena pelo bônus por metadado, um caminho que a produção não usa. Até 10/11/2026 a régua rodou assim, e os números
  medidos antes disso não valem para comparar com a produção. Ao ligar ou desligar uma dessas flags em produção,
  atualize a lista.
- **Com e sem a mudança.** `RAG_FLAGS=<flag_em_teste>` liga flags a mais na conta da rodada; sem ela, a rodada
  mede o caminho de hoje. As duas rodadas no mesmo código comparam a mudança contra a main.
  Os formatos além do PDF (#3536) leem pela estrutura com `rag_corte_formatos`, que está na lista de produção desde
  09/12/2026: para medir o caminho antigo, rode num commit anterior a ela.
- **Fileiras por trecho.** `RAG_LINHAS_POR_TRECHO=<n>` muda quantas fileiras da planilha (XLSX e CSV) vão em cada
  trecho (`PlanilhaBlocos::LINHAS_POR_TRECHO`), para medir o valor sem mudar o código. Vale também no
  `medida_sem_ia.rb`.
- **Segmento.** `RAG_SEGMENTO=seguros/corretora` faz o agente nascer com a marca de base desse segmento, como numa
  conta de seguros em produção, e a resposta recebe o bloco do segmento. Sem ela, o agente fica sem base. O segmento
  depende da base, não é flag: nas condições gerais de seguro baixadas por `baixar_reais.sh` (`pdf.pdf`, auto,
  gabaritos `pdf.yml`; `pdf-real2.pdf`, residencial, gabaritos `pdf-real2.yml`), passe `RAG_SEGMENTO=seguros/corretora` para
  medir o caminho de produção; nas outras bases (json, planilha, site...), rode sem ele.
- **IA paga.** A ingestão (classificador e embedding) e, com `RESPOSTA=1`, a resposta e o juiz usam a chave da
  OpenAI. Só rode com teto aprovado. `TETO_USD` vale para cada base da rodada.
- **Chave só pela entrada padrão.** `grep -m1 '^OPENAI_API_KEY=' <segredos> | cut -d= -f2- | ... rodar.sh ...`, no nó
  que tem o arquivo de segredos ou por pipe ao `maccluster exec`. A rodada grava a chave no banco local de teste e a
  apaga no fim (com `VACUUM FULL` da tabela), mas o WAL do Postgres de teste guarda a escrita até ser reciclado: a
  chave só sai de vez do disco com o `dropdb` do banco de teste, ao fim da medida.
- **Uma rodada por vez.** Duas em paralelo disputam a mesma chave no mesmo banco.
- **`SAIDA` fora de qualquer repositório.** O detalhe por pergunta carrega o texto do material.
- **Banco sujo.** Cada rodada deixa contas, trechos e anexos no banco. Antes da suíte de specs, rode `schema` de novo:
  há specs que contam anexos.
- **Foto.** As fotos vão separadas por vírgula (`foto:bases/foto-1.jpg,bases/foto-2.jpg:...`) e viram materiais do
  mesmo agente.
- **Medida por formato (09/12/2026).** `script/rag_placar/formatos/gerar.rb <pasta>` grava o mesmo material de seguro
  fictício (`formatos/conteudo.yml`) em TXT, PDF, DOCX, MD, JSON, PPTX, XLSX e CSV; o gabarito é
  `docs/audit/2026-12-09-base-conhecimento/gabaritos/formatos.yml`. `MEDIR_COMO_SISTEMA=1` mede cada base pelo
  `medir_base_do_sistema.rb` (continuação com `antes:`, reescrita da busca e corte do prompt, só com a busca híbrida), e
  `RODADAS=2` repete a medida e a resposta (o juiz oscila, #3583). Com `RODADAS`, o `TETO_USD` vale para cada
  base em cada rodada: a base pode gastar até `RODADAS` vezes o teto. `tipo+rotulo:` dá nome à base quando o mesmo tipo
  entra mais de uma vez (`link+pdf-certo:...`).
- **Link para arquivo.** `link:http://127.0.0.1:<porta>/<arquivo>:<perguntas>` baixa de verdade de um servidor de teste
  local (SafeFetch e ArquivoDoLink); só a trava de endereço local sai, e só no processo da régua.
- **PPTX e CSV.** Aceitos pela tela desde o 2b (#3536): a régua os grava com a validação de sempre.
