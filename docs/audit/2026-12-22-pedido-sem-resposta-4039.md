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

**Primeira tentativa de conserto, que não resolveu** (`c7277584ac`): a frase que isenta passou para o fim do parágrafo, com o critério dentro
da condição do convite. Nas mesmas 23 × 10, o caso da revendedora errou **8 em 10** e "Quanto custa esse pra 10 dias?", 2 em 10. Os outros
21 ficaram iguais.

## Onde pôr o convite: triagem de três redações

Só nos dois casos que se mexeram, 20 vezes cada. US$ 0,0189.

| Redação | "Quanto custa esse pra 10 dias?" | "Qual o preço pra revendedora?" |
|---|---|---|
| Antiga, sem o convite | 0 em 20 | 1 em 20 |
| Num parágrafo depois das decisões | 3 em 20 | 4 em 20 |
| **Dentro de `private`, depois de como ler o critério** (escolhida) | 1 em 20 | 5 em 20 |
| Num parágrafo antes das decisões, dizendo que o critério se lê como sempre | 1 em 20 | 20 em 20 |

A escolhida ganhou por pouco da que vem depois das decisões. Pesou também a forma: nada fica solto fora da decisão que o convite muda. Sem o
"para quem", o parágrafo do convite continua antes das decisões.

**Rodada não planejada.** O filtro da triagem deixou passar também a prova dos 73, no `c7277584ac`: 70 de 73, 22 dos 23 obrigatórios,
US$ 0,0063. Não vale como prova.

## A redação escolhida, nas 23 × 10

`a2279d2eb0`, sem falha de rede nem prazo. US$ 0,0199.

| Post | Comentário | Erros, antiga | Erros, nova | Leitura |
|---|---|---|---|---|
| Linha de batons, sem convite | "Qual o preço pra revendedora?" | 2 em 10 (6 `price`, 2 `private`, 2 `no_reply`) | 4 em 10 (5 `price`, 1 `private`, 4 `no_reply`) | variação |
| Seguro auto na legenda, critério de viagem | "Quanto custa esse pra 10 dias?" | 0 em 10 | 2 em 10 (8 `no_reply`, 2 `price`) | variação |
| Os outros 21 | – | 0 em 10 | 0 em 10 | iguais, com a mesma decisão nas 20 vezes |

**Passou no critério, no limite dele.** A diferença foi de 2 nos dois casos, e a nova não ficou melhor em nenhum. Somando a triagem (30 vezes
de cada lado), a revendedora errou 3 em 30 na antiga e 9 em 30 na nova; o outro, 0 e 3. É a mesma diferença por 10, mas as duas medições
apontam para o mesmo lado: pode haver um efeito pequeno que este critério não pega.

## Mudança na regra dos 73

A regra era: nenhum dos 73 casos pode se perder. Mudou, antes da prova do zero, para: um caso perdido só reprova se ele também se perder nas
repetições, pelo critério acima (3 erros a mais que a antiga, em 10).

Motivo: a própria versão antiga erra a revendedora 2 vezes em 10. Numa rodada só, a regra anterior reprova ou aprova o mesmo texto por acaso.

## Decisão: sem convite na legenda, o pedido ao modelo é o de antes

O texto do convite piorava justamente os posts sem convite, onde não traz ganho. Em vez de ajustar a frase até passar:

- **Só entra com o convite.** Sem ele, instruções, entrada e esquema são os da main, letra por letra (`classificador_sem_convite_spec.rb`, 96
  combinações do cuidado contra a impressão digital do que a main montava em `9cbf5764a0`). Com ele, o texto é o da redação escolhida, sem
  mudança (`PedidoComConvite`).
- **Quem diz se a legenda convida é o modelo**, numa pergunta curta e só dela (`ConviteDaLegenda`), a mesma que já servia ao aviso da tela
  (`Promessa`). Não há lista de palavras.
- **Onde a resposta fica:** no `Rails.cache` (Redis em produção), por conta e pela impressão digital da legenda, por 30 dias. Sem migration.
  Legenda editada é outra pergunta. Se o cache se perder, a pergunta é feita de novo.
- **O convite escrito na arte** também conta: a pergunta leva o que a foto mostra, quando a IA já a leu (a impressão digital inclui esse texto).
- **Chave da própria conta**, com o uso contado na feature de quem perguntou. Falha não fica guardada.
- **Na dúvida** (sem resposta, ou certeza abaixo de 0,7), o Classificador inclui o texto: pedido perdido é o defeito. O aviso da tela continua
  calado na dúvida, como antes.

Uma prova dos 73 no desenho anterior tinha começado e foi parada em menos de um minuto, sem resultado. Conta como US$ 0,0063, o preço de uma
prova inteira.

### Régua, escrita antes de rodar

1. **A pergunta da legenda** (`convite_da_legenda_eval_spec.rb`): 23 posts com convite (direto, indireto, em inglês, com erro de digitação,
   só na arte) e 25 sem (opinião, amigo marcado, sorteio, venda, outros, com foto), 3 vezes cada. Zero convite perdido, do lado escolhido na dúvida; nenhuma falha; cada
   falso convite relatado. Os dois lados da dúvida saem da mesma resposta. Mais 2 legendas em que duas pessoas discordariam, só relatadas.
2. **Os pedidos do material:** 3 rodadas do zero, com a régua que já existe. Entra um post com o convite só na arte, medido sem régua: o texto do
   convite fala da legenda e nunca foi medido assim.
3. **Os 73:** uma rodada de conferência, pelo critério de repetição.

Teto de US$ 2,00 no total. Reprovou, para.
