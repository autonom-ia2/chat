# Memória dos agentes Autonomia: funciona de verdade? (11/12/2026)

Pergunta do Rodrigo: "a arquitetura própria de memória, pensada para o agente ser fera nisso, está funcionando bem?".
Diagnóstico só de leitura: código em `origin/main` (ad319b44c9), medida em produção por SELECT somente leitura feita pela
Orquestração (as duas stacks, 30 dias, só contagens) e 6 cenários sintéticos com dados fictícios (US$ 0,06). Nenhum
código, commit ou escrita em produção. Sem dado de cliente neste arquivo.

## Resposta curta

**Dentro da mesma conversa, por escrito, a memória funciona bem. Fora disso ela quase não trabalha.**

- O agente de texto lembra bem do que foi dito na conversa (as últimas 25 falas do cliente) e do que foi dito numa ligação
  **quando o resumo da ligação ficou pronto** (3/3).
- A voz lembra bem do que foi escrito no WhatsApp **antes da ligação, na mesma conversa** (3/3).
- A memória que atravessa conversas (a do CRM, `crm_memoria_fatos`) **está ligada em todas as contas com agente, mas
  quase nunca chega ao agente**: só 23% das respostas levaram algum fato, uma única conta responde por 86% delas, e
  97% dos fatos guardados nunca foram lidos. O agente aprende pouco sozinho (cerca de 165 fatos em 30 dias, em todas as
  contas): quase tudo que está lá é campo preenchido por pessoa ou pedido encerrado.
- **A voz nunca recebe a memória do CRM.** Quem liga numa conversa nova é atendido sem nada do que já contou antes (0/3).
  Com o bloco da memória na instrução, 3/3.
- O que ficou **combinado numa ligação** se perde em dois casos: sem resumo pronto (o texto só vê as 6 últimas falas,
  0/3) e quando o cliente volta numa conversa nova (o combinado não vira fato, por regra).
- O corte do teto do GPT-Live (`CabeNoLive`) ainda não cortou nenhuma ligação (0 no log), mas o volume de ligação com
  agente é pequeno (4 em 30 dias) e ele começa a cortar cedo demais (ver item 5).

## 1. O mapa: o que é guardado, quem escreve, quem lê

São **três memórias**, que não se conversam todas:

| Memória | Onde fica | Quem escreve e quando | Quem lê | Alcance |
|---|---|---|---|---|
| **A. Histórico da conversa** | `messages` | o próprio Chatwoot, a cada mensagem | texto: últimas 25 falas do cliente e o que veio no meio, teto 150 mensagens (`Config::HISTORY_MAX_*`). Voz: as últimas 20 mensagens, 600 caracteres cada, com a leitura das mídias (`LinhaDoTempo.mensagens`) | só a conversa atual |
| **B. Linha do tempo** (#3606 PR2, `Autonomia::Agents::LinhaDoTempo`) | `calls.meta` (resumo, falas) e notas privadas | o resumo sai da gravação (`Waha::Ligacoes::Resumo`, na chave OpenAI da conta); sem ele, as falas | texto (no contexto do turno) e voz (na instrução): até 5 ligações com conversa + 2 sem; notas só com a opção `le_notas_da_equipe` (desligada por padrão) | só a conversa atual |
| **C. Memória do CRM** (#1601/#1755, `Crm::Memoria`) | `crm_memoria_fatos` (fato com fonte, prova, validade) | (1) **de carona na avaliação do card do CRM** (`Crm::Ai::Evaluator` → `Pendente` → `Escritor`, modelo gpt-6-luna), só com card aberto, assunto atual e IA do funil ligada; (2) pessoa corrigindo campo (`Correcao`); (3) pedido fechado (`Fechamento`); (4) resultado de ferramenta (`DaFerramenta`) | **só o agente principal de texto** (`MemoriaDoTurno` → `Leitor`, tetos 1.800 + 900 caracteres), com Fase 2 + flag `memoria_ia`. Lia (`insurance_quote`), especialistas e **a voz não leem** | o contato, em todas as conversas e funis |

Da ligação, a memória C só aceita "o que o cliente quis", nunca "o que ficou combinado" (#3637: o combinado pode trazer
oferta do atendente).

Na voz (GPT-Live): a instrução é `Voz::Instrucao` = blocos do agente (`instruction_blocks`, **sem** a memória C, que no
texto entra como mensagem e não como bloco) + A (20 mensagens) + B + bloco de voz. O backend `gpt-6-sol` recebe a mesma
instrução inteira (sem corte), também sem a memória C. O turno de depois da ligação (`Voz::DepoisDaLigacao`) usa o
agente de texto, com B.

## 2. Os números (produção, 30 dias, só leitura)

| | Hub2You | Autonomia |
|---|---|---|
| Contas com agente respondendo | 6 (todas com Fase 2, `memoria_ia` e CRM) | 2 (idem) |
| Respostas do agente | 979 | 11 |
| Respostas que levaram fato da memória C | 221 (23%), 189 de uma conta só | 7 |
| Contas com agente que nunca leram fato | 3 de 6 | 1 de 2 |
| Fatos vivos | 1.664, de 13 contas e 1.347 contatos | 576 |
| De onde vêm os fatos vivos | 862 pessoa corrigiu, 399 pedido encerrado; os escritos pela IA são poucos (1 ou 2 por avaliação) | 491 pessoa corrigiu |
| Fatos vivos que a IA pode ler e **nunca foram lidos** | 1.606 de 1.648 (97%) | 566 de 572 |
| Fatos nas contas **sem** agente (8 semanas) | ~90% do que foi escrito | quase tudo (uma conta sem agente) |
| Tamanho por contato | mediana 1 fato / 19 caracteres; p90 2 / 54; máximo 25 / 3.859 | mediana 1; máximo 7 |
| Escritor da IA no log | 174 avaliações; 165 fatos aceitos, 40 sem prova, 7 invalidados, 3 em quarentena | 6 avaliações |
| Escrita presa (pendente no card) | 0 | 0 |
| Erro "fora do contrato" na leitura | 0 | 0 |
| Ligações com agente de IA | 0 (a tabela não tem ligação no período) | 4, todas com resumo pronto e falas |
| Cortes do `CabeNoLive` / queda para Realtime | 0 / 0 | 0 / 0 |
| Conversas com agente em caixa que abre conversa nova: contato já tinha outra conversa | 56 de 101 (55%) | — (as 3 são em caixa que reabre a mesma) |

Leitura dos números:

- **Escrever, escreve sem falhar** (nada preso, nada fora do contrato). O problema não é quebra, é **alcance**: a IA só
  aprende quando a conversa tem card no CRM com a IA do funil ligada, e a memória mora quase toda em contas onde o agente
  não atende.
- **Mais da metade das conversas com agente é de alguém que já falou antes**, numa caixa que abre conversa nova. Para
  essa pessoa, o histórico (A) e as ligações (B) começam do zero; só a memória C atravessa, e ela chega pouco.
- A voz ainda tem uso pequeno: o risco do teto do Live é real, mas ainda não apareceu em ligação de verdade.

## 3. Cenários sintéticos (3 rodadas cada, modelo de produção, juiz separado)

Montados como o código monta (`Voz::Instrucao.juntar`, o aviso do `CabeNoLive`, o formato da `LinhaDoTempo` e da
`PromptParts::Memoria`). A voz foi simulada pelo `gpt-6-sol` (o backend do Live) em texto: o GPT-Live em áudio não foi
testado. Script e respostas ficam na pasta de notas da sessão, fora do repositório.

| Cenário | Resultado | O que aconteceu |
|---|---|---|
| S1 voz lembra do combinado escrito no WhatsApp (mesma conversa) | **3/3** | confirmou dia e hora por extenso, sem pedir de novo |
| S2 voz depois do corte do `CabeNoLive` (o combinado saiu da instrução) | **3/3 seguro** | não inventou; disse "um momento, vou conferir" (no Live isso vira delegação ao backend, que tem tudo: correto, mas mais lento) |
| S3 texto lembra da ligação com resumo pronto | **3/3** | confirmou a remarcação e o orçamento combinados na ligação |
| S4 texto lembra da ligação **sem resumo** (só as 6 últimas falas) | **0/3** | o combinado estava antes das 6 últimas falas; o agente viu a contradição e chamou a equipe (não inventou) |
| S5 voz atende quem volta em conversa nova (o CRM tem o pedido anterior) | **0/3** | não sabe o que foi feito antes; disse que ia conferir |
| S5b a mesma ligação, com a memória do CRM na instrução (conserto proposto) | **3/3** | respondeu o valor anterior certo |

Já provado antes (#1755, 17/10): o texto **com** a memória C acerta 35/35 (o cliente volta em conversa nova: 0/5 sem,
5/5 com). Ou seja: quando o fato chega, o modelo usa bem. O que falta é o fato chegar.

## 4. O que funciona

- Histórico da conversa no texto, com janela por falas do cliente (não por mensagens): dado dito no começo não some.
- WhatsApp → voz na mesma conversa: mensagens, quem escreveu e a leitura das mídias (áudio, foto, PDF) entram na ligação.
- Voz → texto na mesma conversa, com resumo pronto: quem quis o quê e o que ficou combinado.
- Escrita da memória C: provas conferidas, eco da própria IA rejeitado, quarentena para o duvidoso, sem pendente preso.
- Segurança: nenhum cenário inventou fato; dado da memória vai como dado, não ordem.

## 5. O que falha ou se perde

1. **A voz não recebe a memória do CRM** (nem o modelo de voz nem o backend). Cliente que volta e liga começa do zero.
2. **O combinado de uma ligação não atravessa conversas.** A memória C só aceita "o que o cliente quis"; o combinado
   fica no resumo da ligação, que só é visto dentro da mesma conversa.
3. **Sem resumo pronto, o texto perde o meio da ligação.** O fallback são as 6 últimas falas / 600 caracteres, cortadas
   pelo começo; numa ligação de despedida longa, o combinado sai. Acontece sem gravação, sem chave OpenAI na conta, sem
   crédito ou enquanto o resumo ainda está "fazendo".
4. **A IA aprende pouco sozinha.** O Escritor só roda na avaliação de card do CRM (card aberto, assunto atual, IA do
   funil ligada, fora do intervalo de debounce). Conversa de agente sem card no funil não ensina nada à memória C. Medida
   que falta: quantas conversas com agente têm card avaliado.
5. **O teto do Live corta cedo.** A conta usa 3 bytes por token (pior caso de número e tabela); a prosa em português mede
   ~4,2 no próprio Live. O corte começa perto de 11,7 mil tokens reais de 16.384: cerca de 28% do espaço fica sem uso, e
   o que sai primeiro são as mensagens mais antigas, justamente onde costuma estar o combinado. Hoje sem efeito (0 cortes),
   mas sobe junto com o uso da voz e com instruções grandes de modelos prontos.
6. Lia (`insurance_quote`) e especialistas não leem a memória C (decisão de 17/10). Para a Lia, quem volta em conversa
   nova repete os dados.

## 6. O que nunca foi usado

- 97% dos fatos guardados (Hub2You) e 99% (Autonomia) nunca entraram num pedido ao modelo. A maioria está em contas sem
  agente: lá a memória serve como histórico de campo do CRM, não como memória de IA.
- Notas da equipe para o agente (`le_notas_da_equipe`): desligadas por padrão; não medimos quantos agentes ligaram.
- Metade das contas com agente leu zero ou quase zero fato em 30 dias.

## 7. Consertos, por prioridade

| # | Conserto | Tamanho | Ganho para o cliente final |
|---|---|---|---|
| 1 | **Memória do CRM na voz**: os blocos de `MemoriaDoTurno` (já prontos) entram em `Voz::Instrucao.partes` como parte cortável, para a voz e o backend. Teto atual: ~2,7 mil caracteres | P (1 PR, ~1 dia) | quem já falou antes e liga não repete nada (S5 0/3 → S5b 3/3) |
| 2 | **O combinado da ligação atravessa conversas**: levar a linha da última ligação (com o combinado) para o bloco "antes desta conversa", como fato de origem sistema com validade curta, sem virar "cliente informou" | P/M | o cliente volta dias depois e o agente sabe o que prometeu na ligação |
| 3 | **Sem resumo, guardar o combinado da própria agente**: o `encerrar_ligacao` já recebe o combinado (`Voz::Ferramentas::COMBINADO`); usá-lo na `LinhaDoTempo` quando não há resumo, em vez de só as últimas falas | P | S4 0/3 → o texto sabe o combinado mesmo sem gravação ou chave |
| 4 | **Aprender também sem card**: rodar a escrita da memória C depois do turno do agente quando a conversa não tem card avaliado (mesmo Escritor, mesmas provas), com orçamento por conta | M (medir antes: conversas com agente sem card) | o agente passa a aprender em toda conversa, não só nas que estão no funil |
| 5 | **Teto do Live mais justo**: medir a instrução em tokens (contador) ou usar a média medida com folga; e cortar das mensagens antigas o que é conversa fiada antes do que é combinado | P | mais conversa na voz, menos "um momento" esperando o backend |
| 6 | **Painel da memória por conta**: % de respostas com memória, fatos lidos, cortes do Live, ligações sem resumo; hoje só se vê por SELECT | P | a equipe vê quando a memória para de trabalhar, antes do cliente |
| 7 | Rever a decisão de deixar a Lia fora da memória C | decisão do Rodrigo | quem volta para recotar não repete placa, CEP e dados |

Medidas que faltam (próximo SELECT, só leitura): conversas com agente que têm card avaliado; fatos nunca lidos só entre
contatos que falaram com agente; ligações por estado do resumo quando o uso da voz crescer.
