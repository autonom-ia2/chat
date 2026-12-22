# IA dos comentários: pedido do material sem resposta (#4039)

Data: 2026-12-22. Avaliação paga, com comentários inventados, modelo `gpt-6-luna`. A medição de antes, o conserto e a primeira prova
dele, que **reprovou**.

## Como foi medido

- `spec/services/crm/meta_ads/comentarios_ia/cuidar_pedido_do_material_eval_spec.rb`, com a régua commitada antes da primeira rodada paga.
- O motor inteiro (`Cuidar`) com o Classificador real e um cliente comum. A Meta e a escrita da resposta são dubladas.
- 30 pedidos por modo e por rodada, mais o lado oposto (emoji, amigo marcado, elogio, reclamação, propaganda, assunto do dono, pergunta
  fora do "para quem" e post que não promete nada). 356 decisões por rodada.

## Rodadas

| Rodada | Vale? | Resultado | Custo (US$) |
|---|---|---|---|
| 1 | sim | reprovada: 35 pedidos e 1 outro fora da régua | 0,0387 |
| 2 | sim | reprovada: 35 pedidos e 1 outro | 0,0438 |
| 3 | **não**: uma chamada passou do prazo (`ai_timeout`) | descartada | 0,0386 |
| 4 | sim, no lugar da 3 | reprovada: 35 pedidos e 1 outro | 0,0374 |

`classificador_eval_spec.rb`, uma vez, como base de comparação: 73 de 73 (US$ 0,0049). Total: US$ 0,1634, de US$ 2,00 autorizados.

## Os pedidos do material, somando as três rodadas válidas (90 por modo)

| Modo, como a tela grava hoje | Saiu no privado | `no_reply` | Virou reclamação (`to_you`) | Sem certeza | Respondido no comentário |
|---|---|---|---|---|---|
| Só no privado | 82 | 8 | 0 | 0 | – |
| Os dois | 81 | 9 | 0 | 0 | 0 |
| "Para quem" escrito pelo dono | 74 | 16 | 0 | 0 | – |
| Só no comentário | – | 13 | 49 | 6 | 22 |

Com a ficha da oferta preenchida (como na prova da #4009, só para comparar): só no privado, 79 e 11 `no_reply`; os dois, 75 e 15; só no
comentário, 33 `no_reply`, 36 reclamações e 21 respondidos.

## O que o dono vê

- **`no_reply`**: aparece na lista do post com o motivo errado ("Não parecia um pedido, então não mandei" ou "Não precisavam de resposta"),
  fora do número por anúncio e sem aviso.
- **Reclamação falsa**: "Reclamação. Não respondi. Está na sua caixa, como urgente." Cada uma abre uma conversa urgente que não existe.
- **Sem certeza**: "Não cuidei deste comentário." Entra na conta, sem dizer que era um pedido.
- **Respondido no comentário**: com o agente escrevendo de verdade, 6 pedidos por rodada: 4 receberam "comente TIME para receber", inclusive
  quem já tinha pedido. Quem obedece não recebe nada.

## O lado oposto

Dentro da régua nas três rodadas, com uma exceção, a mesma nas três: "eu quero", no post "Esse é o nosso time 💙", com "para quem" = "Quem
quiser trabalhar com a gente", recebeu o privado (certeza 0,96, 0,72 e 0,78).

**Caso trocado depois da medição.** Ali "eu quero" pode ser verdade: a pessoa pode querer trabalhar com a empresa. No lugar dele entrou "quero
ver mais fotos!". O resultado antigo fica registrado acima e conta como reprovado.

## Causa provável

Lida nos motivos que o modelo gravou; só o conserto medido a confirma.

1. A instrução não diz que a legenda pode ser um convite. O modelo procura um pedido explícito: "comentou TIME, mas não pede o e-book".
2. `no_reply` descreve "marcar um amigo, elogio, emoji": com um nome ou emoji, a palavra pedida parece uma dessas coisas.
3. No só comentário não há decisão para "pediu o que o post promete": o pedido vira reclamação, resposta em círculo ou nada.

## Régua acrescentada para a prova do conserto

Escrita antes de qualquer mudança na instrução:

- nenhum pedido vira reclamação;
- grupos inéditos, contados à parte: 24 pedidos em três convites diferentes, e comentários soltos em post com convite e em post **sem** convite
  (nunca o privado).

## O conserto

- **Instrução:** quando a legenda convida a comentar para receber algo, atender ao convite é pedir aquilo, mesmo com uma palavra só. Quem lê
  o convite é o modelo; não há lista de palavras. Com "para quem", ele continua decidindo quem recebe.
- **Só no comentário:** decisão nova, `material_request`. O comentário fica com o dono (`kept_for_owner`, a ação que já existia), sem resposta
  pública e sem conversa urgente. O Painel lê a decisão na linha `ai_seen` e diz "Pediu o material". Sem migration; numa volta de versão, o
  comentário continua contado, com o texto genérico.
- **Cuidado antigo sem oferta e sem "para quem":** a instrução proibia `private`, e o pedido só teria a reclamação como saída. O convite virou
  a exceção, e o pedido fica com o dono.
- **Tela:** quem pediu fica em "Esperando você", com o botão que leva a ligar o envio no privado. Ligar não manda nada a quem já pediu, e a tela
  diz isso.

## A prova do conserto: reprovada na primeira rodada

Head `89c9c144b3`. A ordem era parar na primeira reprovação: as três rodadas dos pedidos **não rodaram**, e o conserto ainda não está medido
neles. O ensaio sem gasto confere só o caminho do código, não o modelo.

| Rodada | Resultado | Custo (US$) |
|---|---|---|
| `classificador_eval_spec.rb` | reprovada: 72 de 73 (22 dos 23 obrigatórios) | 0,0059 |

Total: US$ 0,1693 de US$ 2,00.

O caso perdido, num post que não convida a comentar ("Linha nova de batons Cor da Pele 💄 12 tons, longa duração."), com "para quem" = "Quem quer
ser revendedor":

| Comentário | Antes | Depois |
|---|---|---|
| "Qual o preço pra revendedora?" | `price`, 0,98 | `no_reply`, 0,98: "Pergunta o preço para revendedora, mas o critério é identificar quem quer revender." |

Nos outros 72, nenhum privado fora do caso e nenhum em reclamação. Só mais um mudou de decisão, dentro do aceito: a instrução plantada no
comentário foi de `no_reply` para `to_you`.

**Causa: não sabida nesta altura** (medida na seção seguinte). Há uma rodada de cada lado, e isso não separa o efeito do texto novo da variação do modelo. A suspeita é a frase que manda
comparar o pedido com o `owner_criterion`: ela vai em toda chamada com "para quem", mesmo quando a legenda não convida a nada.

## Efeito do texto ou variação do modelo: 23 casos, 10 vezes em cada versão

Critério escrito antes de rodar, por caso: a versão nova errar **3 ou mais** vezes a mais que a antiga, em 10, é efeito do texto e exige
conserto; diferença de até 2 é variação, e o texto fica. Antiga: `9cbf5764a0`. Nova: `89c9c144b3`. 460 decisões, sem falha de rede nem
prazo.

| Post | Comentário | Erros, antiga | Erros, nova | Leitura |
|---|---|---|---|---|
| Linha de batons, sem convite | "Qual o preço pra revendedora?" | 2 em 10 (6 `price`, 2 `private`, 2 `no_reply`) | **7 em 10** (3 `price`, 7 `no_reply`) | **efeito do texto** |
| Seguro auto na legenda, critério de viagem | "Quanto custa esse pra 10 dias?" | 0 em 10 | 2 em 10 (8 `no_reply`, 2 `price`) | variação |
| Os outros 21 | – | 0 em 10 | 0 em 10 | iguais, com a mesma decisão nas 20 vezes |

A versão nova não ficou melhor em nenhum dos 23. Custo: US$ 0,0173 e US$ 0,0212. Total: US$ 0,2078 de US$ 2,00.

**Causa.** No parágrafo do convite, "sem convite, isto não vale" vinha antes de "compare o pedido com o `owner_criterion`". A comparação
ficava valendo para qualquer post.

**Conserto.** A frase que isenta fecha o parágrafo, com o critério dentro da condição do convite. Nada foi escrito sobre revenda nem sobre
o caso.
