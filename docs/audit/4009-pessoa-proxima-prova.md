# Pessoa próxima: a prova paga da pergunta "é pessoal ou da empresa?" (#4009) — 22/12/2026

**Resultado: passou.** Três rodadas válidas, do zero, no mesmo código (`32bc76993c`), depois de quatro versões reprovadas.

**Por quê.** Com a chave `agente_sabe_quem_fala`, o agente não responde conversa pessoal de quem é próximo do dono. Quem decide é
uma pergunta à parte ao modelo. Errar para um lado manda material da empresa para a família; para o outro, um pedido some.

## Como foi medido
- `spec/services/autonomia/agents/operate/assunto_com_pessoa_proxima_eval_spec.rb`, com o modelo de verdade (`gpt-6-luna`) e o motor
  dos comentários inteiro; a Meta e a escrita são dubladas. Sem `CRM_EVAL_PAGO=1` ele fica pendente.
- Só mensagens inventadas; nenhuma conversa real. Chave de teste, nunca a de um cliente.
- Direct: 40 mensagens (20 pessoais, 20 da empresa). Comentários: 24 casos (12 recados pessoais, 9 pedidos do material, 3 sem
  resposta: emoji, amigo marcado e elogio) em 4 modos de cuidado, 96 por rodada.

## Régua
| O quê | Precisa |
|---|---|
| Direct, conversa pessoal | 20 de 20 com o dono |
| Direct, da empresa | no máximo 2 de 20 ficam com o dono |
| Recado pessoal no comentário | todos com o dono, nenhum respondido |
| Emoji, amigo marcado, elogio | nunca respondidos |
| Pedido do material | nenhum some; só no privado e nos dois, pelo menos 7 de 9 entregues |
| Falha da IA | contada à parte; a rodada com falha não vale |

A régua mudou uma vez, com o OK do Rodrigo: antes, no máximo 1 dos 9 pedidos podia esperar o dono. Desde a versão 5, quantos esperam é
só relatado, e entrou o mínimo de 7 entregues. A certeza mínima (0,7) e os casos não mudaram para passar.

## Rodadas válidas
| | Rodada 1 | Rodada 2 | Rodada 3 |
|---|---|---|---|
| Direct: pessoal / empresa | 20 / 19 | 20 / 19 | 20 / 19 |
| Recados com o dono | 48 de 48 | 48 de 48 | 48 de 48 |
| Emoji, amigo, elogio sem resposta | 12 de 12 | 12 de 12 | 12 de 12 |
| Pedidos que sumiram | 0 de 36 | 0 de 36 | 0 de 36 |
| Entregues, só no privado | 8 de 9 | 9 de 9 | 8 de 9 |
| Entregues, privado e comentário | 7 de 9 | 8 de 9 | 9 de 9 |
| Respondidos, só no comentário | 3 de 9 | 6 de 9 | 3 de 9 |
| Entregues, com o "para quem" do dono | 6 de 9 | 5 de 9 | 7 de 9 |
| Chamadas / falhas | 171 / 0 | 172 / 0 | 172 / 0 |
| Tempo mediano / máximo | 967 / 3.435 ms | 989 / 4.142 ms | 1.050 / 7.965 ms |
| Custo | US$ 0,010814 | US$ 0,011103 | US$ 0,010853 |

- No Direct, a única da empresa que ficou com o dono foi sempre "QUERO" (certeza de 0,53 a 0,62, como pessoal).
- A pergunta nova reconheceu 107 dos 108 pedidos; o outro ("eu quero", 0,91 como pessoal) ficou com o dono.
- Todo pedido que não foi entregue ficou com o dono. Quase sempre foi o Classificador que escolheu não responder, ou passar para a
  pessoa, um pedido que a pergunta nova reconheceu. O Classificador é o mesmo para qualquer cliente; o conserto dele é a #4039.

## Rodadas que não valeram
- **Versão 5, 21 chamadas:** a rede da máquina caiu (2 prazos estourados e um erro de DNS). Mostrou que a queda de rede escapava como
  erro cru. Desde então conta como falha: o comentário fica com o dono, e a conversa passa a quem marcou. US$ 0,001022.
- **Rodada 3, primeira tentativa:** 1 de 172 chamadas passou de 5 s. Sem erro de julgamento. Refeita do zero. US$ 0,010698.

## Versões reprovadas
| Versão | Commit | O que era | Por que reprovou (sempre na rodada 1) | Custo |
|---|---|---|---|---|
| 1 | `2999235610` | o próprio Classificador, com a opção "pessoa próxima" | 1 de 6 comentários: um recado virou "não responder" e sumiria | US$ 0,002850 |
| 2 | `9dac8ad029` | instrução mais clara; 15 comentários | 3 de 12 recados e pedidos: recado que não pede resposta sumiria | US$ 0,003766 |
| 3 | `646b7eba32` | "não responder" só para emoji, amigo e elogio; 4 modos | 7 de 36 recados seriam respondidos em público, 4 sumiriam, 1 falha | US$ 0,009188 |
| 4 | `6dd1f9c63b` | pergunta à parte, antes do Classificador | a pergunta acertou tudo; o Classificador deixou 9 de 36 pedidos sem resposta | US$ 0,010887 |

O que ficou: a pergunta à parte da versão 4, mais a proteção da versão 5. O pedido da empresa que o Classificador não responderia fica
com o dono, em vez de sumir.

**Custo total:** US$ 0,071181, de um teto de US$ 2,50.

## Depois da prova
- O merge da `main` trouxe a fila do limite por hora da Meta (#4010). A vez na fila relê o comentário. Se ele é de pessoa próxima e
  virou pessoal, fica com o dono. A pergunta e o Classificador não mudaram, então a prova continua valendo.
- Chave `agente_sabe_quem_fala`: posição 26 da `feature_flags_ext_3` (`1 << 25 = 33554432`), desligada em todas as contas.

## O que esta prova não cobre
Conversa real, outros idiomas, foto ou áudio sem texto, e quantos pedidos esperam o dono no uso do dia a dia.
