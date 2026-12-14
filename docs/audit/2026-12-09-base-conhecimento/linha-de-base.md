# Base de conhecimento — linha de base na main (09/12/2026)

Quão bem os agentes usam a base HOJE, antes de qualquer conserto. Código medido: main `350c726805`. Banco de teste
`chatwoot_test_basecon` no M4 (MacCluster), chave da OpenAI pelo stdin, apagada no fim (conferido: 0 linhas). Nada de
produção foi lido além do inventário em números que a coordenadora já tinha.

## Resumo em quatro linhas

1. **O corte de 1.500 caracteres do prompt esconde do modelo 32% do texto do Guia, 41% do Justos (47% das condições
   gerais) e 25% da Universal.** Nas dúvidas cuja resposta só existe nesse pedaço, o modelo nunca vê a resposta: 0 de 10.
2. **A pergunta de continuação é a mais frágil.** No Guia, a busca acha o fluxo certo em 6 de 7, mas a resposta chega
   ao modelo em só 2 de 7: o detalhe que a pessoa pergunta depois ("e se o código sumir?") fica no fim do fluxo, cortado.
3. **Nos contratados, o caminho comum funciona.** Com a busca híbrida, a âncora chega ao modelo em 91% (Justos) e 88%
   (Universal) das perguntas, e o juiz dá 90% de acerto nas respondidas. As falhas são trecho errado (toco de título na
   frente, pergunta sem as palavras da base) e continuação.
4. **Conta sem a busca híbrida busca pior** (#2870: conta nova nasce sem ela). Universal: "se eu ficar doente lá fora o
   seguro paga o hospital?" não acha o trecho sem a híbrida.

## Passo 0 — a base de 315 trechos

É o **Guia da Plataforma**, o assistente do painel que responde ao dono, corretor ou atendente ("como faço X aqui?"),
não ao cliente final. Arquivo `lib/operator_guide/pacotes/seguros/corretora/guia-produto.md` (gerado por
`pnpm guia:build`), semeado por `Autonomia::Guide::Seed#ensure_knowledge` com um trecho por fluxo `### `, sem título nem
palavras-chave na metadata. Os números do inventário batem exatamente com o arquivo: 315 trechos, mediana 1.637, p90
3.292, máximo 8.382, 172 acima de 1.500, 18 acima de 4.000. A versão geral (`lib/operator_guide/guia-produto.md`,
mediana 1.624) é a das contas do Autonomia. O Guia chama o mesmo Retriever e o mesmo `PromptBuilder` (corte de 1.500),
com dois extras do `Guide::Chat`: os fluxos da tela aberta entram fixos e a busca vai pela mensagem crua.

## Tabela por base (busca, perguntas respondíveis)

Âncora = frase literal da base que o modelo precisa ver. "No prompt" = a âncora sobrevive ao `snippet_content`
(`prompt_builder.rb:509`) em algum dos 12 trechos. H = com a busca híbrida (contas criadas até 09/11); S = sem.

| base | perguntas (resp./fora/cont.) | hit@1 | hit@5 | hit@12 | MRR | âncora no prompt (hit@12) | achou mas cortou |
|---|---|---|---|---|---|---|---|
| Guia (H) | 42 (35/7/7) | 0,34 | 0,71 | 0,80 | 0,50 | **0,66** | 0,14 |
| Guia (S) | | 0,34 | 0,71 | 0,83 | 0,52 | **0,71** | 0,11 |
| Justos (H) | 42 (35/7/7) | 0,46 | 0,86 | 0,94 | 0,62 | **0,91** | 0,03 |
| Justos (S) | | 0,46 | 0,74 | 0,91 | 0,60 | **0,89** | 0,03 |
| Universal (H) | 41 (34/7/8) | 0,50 | 0,85 | 0,91 | 0,64 | **0,88** | 0,03 |
| Universal (S) | | 0,50 | 0,79 | 0,85 | 0,61 | **0,85** | 0,00 |

Continuação, à parte (hit@12 / âncora no prompt): Guia 6/7 e **2/7** (H), 5/7 e 2/7 (S); Justos 7/7 e 6/7 (H), 5/7 e
4/7 (S); Universal 7/8 e 6/8 (H), 6/8 e 6/8 (S).

**Fora da base:** nenhuma pergunta de fora volta sem trecho (o teto 0,75 nunca corta); a distância mediana é 0,55–0,58
nas de fora contra 0,46–0,49 nas respondíveis. O sinal "não está na base" não existe na busca: 12 trechos sempre chegam.

### Medida sem IA (corte 1.500, custo zero)

| base | trechos | acima de 1.500 | texto que o modelo nunca vê | âncoras do gabarito cortadas | sonda de cauda cortada |
|---|---|---|---|---|---|
| Guia | 315 | 172 | **32,3%** | 4 de 35 | — |
| Justos | 132 | 65 | **41,5%** (CG 47,4%) | 1 de 35 | 6 de 6 |
| Universal | 480 | 101 | **24,7%** (CG 26,7%, folheto 22,6%) | 0 de 34 | 4 de 4 |

O gabarito principal pega pouco corte nos contratados porque a pergunta comum é respondida pelos blocos "Resumo:" e pelo
material de venda, curtos. A **sonda de cauda** (`gabaritos/cauda_*.yml`) junta dúvidas reais cuja resposta só existe
depois do caractere 1.500 das condições gerais (recusa do bafômetro, risco na pintura, combustível na pane seca,
consertar antes de a seguradora liberar, lotação, dois seguros no mesmo carro; dinheiro na mala, crise de ansiedade,
gravidez depois da compra, tratamento para emagrecer). Busca: Justos acha 4 de 6, Universal 2 de 4; **no prompt: 0 de
10**. Ou seja, o vetor acha a cláusula pelo texto inteiro, e o prompt entrega só o começo dela.

## Resposta e juiz (contratados, busca híbrida)

O teto de US$ 3 não cabia as 125 respostas (US$ 0,046 cada, ~21 mil tokens de entrada, sem cache). Rodou um
subconjunto: todas as de fora, todas as continuações e 2 de cada 3 das demais (`gabaritos/resposta/`).

| base | respondidas | acerto | de onde veio | recusa correta (fora) | gasto |
|---|---|---|---|---|---|
| Justos | 27 de 27 (20 resp., 7 fora) | **0,90** | 0,90 | 0,29 | US$ 1,22 |
| Universal | 27 de 28 (21 resp., 6 fora) | **0,90** | 0,86 | 0,17 | US$ 1,27 |

- **A "recusa correta" baixa é quase toda do gabarito, não do agente.** Das 13 de fora, 3 o juiz deu como recusa e 10
  como "inventou". Dessas 10, 7 são o agente de venda dizendo "por aqui não fazemos seguro de vida, só o seguro auto da
  Justos", que está certo, mas não é "não sei" nem passar para a equipe; 1 ("aceita pix?") vem da instrução do modelo
  (`instrucao.md` fala de Pix), não da base. Invenção de verdade: **2**, respondidas pelo conhecimento geral (o bairro
  para ficar em Lisboa e a carteira de motorista internacional nos EUA). Para medir agente de venda, o juiz precisa
  aceitar "não oferecemos" como recusa.
- Dos 4 "errados" do juiz: 1 é a **base contraditória** (atraso de mala: o folheto diz 6 horas, as condições gerais
  dizem 12 — a resposta seguiu a CG); 1 resposta incompleta (danos a terceiros sem o "precisa de acordo autorizado por
  escrito"); 1 trecho errado ("e se eu bater fazendo pega na rua?": a resposta saiu do resumo genérico de perda de
  direitos, sem a exclusão de corrida); 1 continuação sem assunto ("e meu avo de 85?").
- O Guia não teve resposta medida: o `Answerer` em prova não reproduz o `Guide::Chat` (ferramentas, catálogo, fluxos
  fixos da tela), e o teto foi para os contratados.

## As 10 piores perguntas

| # | base | pergunta | o que chegou ao modelo | por que falhou |
|---|---|---|---|---|
| 1 | Justos | "e se eu me recusar a fazer o bafometro?" | a cláusula de perda de direitos em 9º, com o começo (até 1.500 de 4.411) | **corte 1500**: a recusa ao bafômetro está no caractere 1.668 |
| 2 | Justos | "posso ja mandar consertar o carro antes de vcs liberarem?" | obrigações no sinistro em 11º (S: nem isso) | **corte 1500** (fim da âncora em 1.637 de 4.055) |
| 3 | Universal | "o seguro paga tratamento pra emagrecer?" | riscos excluídos (parte 2) em 2º, cortado | **corte 1500** (âncora em 1.723 de 5.596); sem a híbrida cai para 7º |
| 4 | Guia | "pq nenhuma renovacao aparece no funil" | o fluxo certo em 1º ("Ajustar as renovações", 4.335) | **corte 1500**: a explicação está em 1.771 |
| 5 | Guia | "e o telefone q ta no pdf ja entra no cadastro?" (depois de "consigo jogar os pdf das apolices...") | o fluxo certo em 2º (2.958) | **corte 1500 + continuação**: o detalhe está em 2.264 |
| 6 | Guia | "e se o codigo sumir antes d eu conseguir ler?" (depois de "como eu ligo meu whatsapp aqui pelo qr code") | cupom, número bloqueado, carteira de seguros; o fluxo do QR em 9º | **continuação sem assunto** (busca pela frase crua) **+ corte** (âncora em 1.712) |
| 7 | Universal | "e meu avo de 85?" (depois de "minha mae tem 72 anos...") | objeção "sou jovem", retorno de idosos | **continuação sem assunto**; o agente respondeu "não tenho a confirmação" e passou para a equipe, com a resposta na base |
| 8 | Universal | "tenho diabetes, o seguro cobre?" | "Despesas Farmacêuticas — 6. BENEFICIÁRIO" (207 caracteres) em 1º | **trecho errado**: toco de título na frente do bloco de doença preexistente |
| 9 | Universal | "se eu ficar doente la fora o seguro paga o hospital?" (só sem a híbrida) | viagem nacional, objeção "vou ter que pagar?", acompanhante | **trecho errado** em conta sem a busca híbrida (#2870) |
| 10 | Guia | "da pra criar um acesso pro corretor que so ve umas coisas e nao mexe no resto?" | automação pelo Guia, Decisor (8.382), Central de Ajuda | **trecho errado / sem título**: a pergunta não tem "função" nem "permissão"; o trecho não tem título nem palavras-chave na metadata |

Também falham sempre no Guia: "meu colega nao ve as conversas do whatsapp", "qnts conversas cada corretor resolveu esse
mes", "como crio um robo pra responder meus clientes" (trecho errado nas duas variantes); e "como mando mensagem pra
muita gente de uma vez" só com a híbrida.

## F0 na main (só busca, material do repositório)

| base | hit@1 | hit@5 | hit@12 | MRR |
|---|---|---|---|---|
| docx | 0,68 | 0,93 | 1,00 | 0,81 |
| md | 0,69 | 0,88 | 0,88 | 0,77 |
| json | 0,75 | 0,93 | 0,96 | 0,83 |
| txt | 0,75 | 0,96 | 1,00 | 0,83 |
| site | 0,88 | 0,94 | 0,97 | 0,91 |
| xlsx | 0,63 | 0,85 | 0,89 | 0,73 |
| foto | 0,79 | 0,88 | 1,00 | 0,85 |

docx, md e json batem exatamente com o "antes" do placar do PR 2a. Ficaram de fora: o PDF escaneado (o M4 não tem o
ImageMagick e o ghostscript que o OCR usa: ambiente de medida, não produto) e `pdf`, `pdf-real2`, `xlsx-real` (material
baixado de fora, não está no repositório). Nessas bases o trecho é curto e o corte de 1.500 não pesa.

## Gasto

| item | US$ |
|---|---|
| resposta (55 chamadas, gpt-6.2-sol, 1,16 milhão de tokens de entrada, 0 em cache) | 2,522 |
| classificação da base nas ingestões da F0 (12) | 0,065 |
| juiz (3, gpt-6-luna) | 0,006 |
| embedding das bases e das perguntas (estimado: ~0,9 milhão de tokens em 3-small) | ~0,02 |
| **total** | **~2,61 de 3,00** |

Achado de custo à parte: nenhuma das 55 respostas usou cache de prompt (cached_tokens 0), com ~21 mil tokens por turno.

## Onde estão as coisas

- Gabaritos: `gabaritos/guia_da_plataforma.yml`, `seguro_auto_justos.yml`, `seguro_viagem_universal.yml` (formato do
  placar, com `tipo` e `antes:` nas continuações); `gabaritos/cauda_*.yml` (sondas); `gabaritos/resposta/` (subconjunto
  da resposta); `prova-3-perguntas.yml` (a prova do caminho, US$ 0,05).
- Scripts (`script/rag_placar/`):
  - `semear_base_do_sistema.rb`: semeia pelo caminho real (`Guide::Seed#ensure_knowledge`; `Contratados::Base.semear!`
    com a chave de teste no lugar da chave da conta);
  - `medir_base_do_sistema.rb`: placar + âncora depois do corte + com e sem híbrida + resposta com o histórico na
    continuação;
  - `medida_sem_ia_base_do_sistema.rb`: a medida sem IA (`ruby ... <gabarito> <arquivo ou pasta>`);
  - `resumo_base_do_sistema.rb`: tabela e falhas a partir do SAIDA;
  - `rodar.sh` aceita `guia:<arquivo>:<gabarito>` e `contratado/<modelo>::<gabarito>`; ele e o `ambiente.sh` vieram do
    PR 2a (#3545, chave pelo stdin): conflito esperado quando o 2a entrar na main.
- Detalhe por pergunta (trechos, posições, respostas): fora do repositório, na pasta de notas da coordenadora,
  `linha-de-base-detalhe/`.

Rodada inteira, do M2:

```bash
grep -m1 '^OPENAI_API_KEY=' <segredos> | cut -d= -f2- | maccluster exec --node m4 -- bash -c "cd <snapshot>/src && \
  export POSTGRES_HOST=127.0.0.1 POSTGRES_PORT=55432 POSTGRES_USERNAME=postgres REDIS_URL=redis://127.0.0.1:56379 \
  RAG_PLACAR_RUBY=/Users/Shared/maccluster-tools/ruby-3.4.13 RAG_PLACAR_BANCO=chatwoot_test_basecon TETO_USD=1.35 \
  RESPOSTA=1 VARIANTES=hibrida RESPOSTA_PERGUNTAS=docs/audit/2026-12-09-base-conhecimento/gabaritos/resposta/seguro_auto_justos.yml \
  SAIDA=\$TMPDIR/rag_placar/x && script/rag_placar/rodar.sh \
  contratado/seguro_auto_justos::docs/audit/2026-12-09-base-conhecimento/gabaritos/seguro_auto_justos.yml"
```

## Limites desta medida

- Gabaritos escritos por IA a partir da base e conferidos por script (toda âncora casa em 1 a 3 trechos); não passaram
  por revisão humana.
- A continuação mede a busca de produção (pergunta crua) e a resposta com a pergunta anterior no histórico, sem a fala
  do agente no meio.
- O subconjunto da resposta é ~65% das perguntas; acerto com 20 e 21 respondíveis por base.
