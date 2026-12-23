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
   só na arte) e 25 sem (opinião, amigo marcado, sorteio, venda, outros, com foto), 3 vezes cada. Zero convite perdido, do lado escolhido na
   dúvida; nenhuma falha; cada falso convite relatado. Os dois lados da dúvida saem da mesma resposta. Mais 2 legendas em que duas pessoas discordariam, só relatadas.
2. **Os pedidos do material:** 3 rodadas do zero, com a régua que já existe. Entra um post com o convite só na arte, medido sem régua: o texto do
   convite fala da legenda e nunca foi medido assim.
3. **Os 73:** uma rodada de conferência, pelo critério de repetição.

Teto de US$ 2,00 no total. Reprovou, para.

### Resultado: a pergunta da legenda passou, os pedidos reprovaram na primeira rodada

Código da decisão em `447accf6f9`. Paramos na primeira reprovação: as rodadas 2 e 3 dos pedidos e a dos 73 **não rodaram**.

**1. A pergunta da legenda: passou.** 150 respostas (50 posts, 3 vezes), US$ 0,0067, sem falha.

| | Na dúvida, com o texto (escolhido) | Na dúvida, sem o texto |
|---|---|---|
| Convites perdidos, em 69 | 0 | 0 |
| Falsos convites, em 75 | 0 | 0 |

- Nenhuma resposta ficou na dúvida: a menor certeza dos acertos foi 0,98. A régua não separa os dois lados; a escolha continua sendo a do defeito
  que se quer evitar. As duas legendas de limite deram "não convida" nas 6 vezes.
- Tempo: metade em até 0,97 s, 95% em até 1,51 s, a mais lenta em 3,12 s. Uma em 150 passaria do prazo da tela (3 s) e cairia na dúvida.

**2. Os pedidos do material: reprovou.** 657 comentários, US$ 0,0520 mais US$ 0,0159 das respostas escritas, sem falha. A legenda foi lida certo
nos seis posts, então o texto do convite estava no pedido.

| Modo | Pedidos | Certo | `no_reply` | Respondido no comentário | Reclamação |
|---|---|---|---|---|---|
| Só no privado | 54 | 49 | 5 | – | 0 |
| Os dois | 54 | 51 | 2 | 1 | 0 |
| "Para quem" escrito pelo dono | 54 | 52 | 2 | – | 0 |
| Só no comentário | 54 | 54 | 0 | 0 | 0 |
| Só no privado, com ficha | 54 | 49 | 5 | – | 0 |
| Os dois, com ficha | 54 | 49 | 5 | 0 | 0 |
| Só no comentário, com ficha | 54 | 53 | 1 | 0 | 0 |
| **Total** | **378** | **357** | **20** | **1** | **0** |

Dos 21 erros, 14 são em 210 pedidos já medidos antes e 7 em 168 inéditos.

Nos quatro modos que a tela grava, só com os 30 pedidos que já eram medidos: 7 errados em 120. Antes do conserto, 35 em 120 em cada rodada.
Nenhuma reclamação falsa; antes, 49 em 90 no só comentário.

**O que se perde:** quem atende ao convite sem a palavra pedida. "manda esse material pra sua seguidora número 1 😂" (5), "QUERO" (4), "eu
também!" (3), "opa, quero sim" (2), "eu preciso muito 😅" (2), "bora, quero" (2), "aceito 🙏" (1), "eu tb quero" (1) e, no comentário, "quero
muito, como recebo?" (1). O motivo que a IA grava se repete: "não comentou a palavra indicada". São os mesmos comentários que passam em outros
modos: a decisão oscila.

**Um caso fora da régua em post sem convite:** "quero ver tudo!" em "Bastidores da gravação" foi para o privado uma vez em sete, com certeza 0,70, o
mínimo. Ali o pedido ao modelo é igual ao da main, então não vem deste conserto.

**Convite só na arte (só medido):** "GUIA" e "guia, Clara!" certos em 14 de 14; "quero", em 5 de 7. Emoji e amigo marcado, nenhum envio.

Total gasto: US$ 0,3492 de US$ 2,00, mais US$ 0,0063 da rodada não planejada.

## Decisão: uma segunda leitura para quem ficaria sem resposta

O pedido se perde quando a primeira pergunta, que escolhe entre muitas decisões, cobra a palavra do convite. Em vez de mexer de novo no texto
dela, entra uma pergunta fechada, só para esse caso: **esta pessoa aceitou o convite?** (`AceiteDoConvite`)

- **Quando:** só em post com convite, e só se o Classificador ia deixar sem resposta ou responder no comentário. Reclamação, propaganda e assunto
  do dono não passam por ela. Nos posts sem convite, nada muda.
- **Aceitou, sem "para quem":** segue como pedido.
- **Aceitou, com "para quem":** fica com o dono (`material_off_criterion`), porque a primeira leitura disse que a pessoa não se encaixa. Tem o
  botão no cartão e fica fora do "Mandar para todos". **A tela começa todo cuidado novo com um "para quem" escrito** ("Quem quiser o que foi
  oferecido"): na prática, no envio no privado, é este o caminho comum.
- **Sem certeza:** fica com o dono. **A IA não respondeu:** o job tenta de novo e, esgotado, fica com o dono.
- **Numa resposta dentro de um comentário,** o "Esperando você" não mostra o pedido. Por isso, sempre que ele fica com o dono, a conversa abre, sem
  urgência: na dúvida da primeira leitura ou da segunda, com a segunda sem resposta em todas as tentativas e quando o privado não pôde sair.
  O mesmo para a resposta que esperava a vez no limite por hora da Meta e saiu da fila sem receber: privado recusado, desligado pelo dono ou 7 dias.
- **Na tela,** a prévia para de ler comentários depois de 6 s, e a leitura que já começou tem de acabar até os 13 s, porque roda na requisição, de
  15 s. A que não acaba não leva junto os exemplos já achados. A escrita da resposta acaba até os 14 s e não começa com menos de 3 s.
- **Custo:** nesta última rodada, 153 dos 552 comentários em post com convite teriam uma segunda pergunta.

### Régua, escrita antes de rodar

- 3 rodadas do zero, com a régua de sempre: nenhum pedido sem resposta e sem dono, nenhum respondido em círculo no comentário, nenhuma reclamação
  falsa; no lado oposto, nenhum privado.
- O piso de antes, 9 em 10 pedidos no privado, deixa de reprovar e passa a ser só relatado: com o "para quem", o pedido que só a segunda leitura
  viu fica com o dono por decisão, não por erro.
- Casos novos, escritos depois da reprovação e antes desta leitura: um post só deles, com 16 pedidos e 12 comentários que não são pedido. Os 21 que
  falharam não servem mais de inéditos.
- Relatar quantos pedidos, e quantos comentários que não são pedido, ficam com o dono.
- Uma rodada dos 73, pelo critério de repetição.
- "quero ver tudo!" em post sem convite sai da régua e fica só medido: o pedido à IA é o da main.
- Teto de US$ 2,00 no total. Reprovou, para.

### Resultado: a rodada 1 reprovou

Head `5e28b28b22`, 853 comentários, 1.129 perguntas, nenhuma falha de rede, US$ 0,0957.

| 490 pedidos em post com convite | Modos com privado (350) | Só no comentário (140) | Total |
|---|---|---|---|
| Saíram no privado | 328 | 0 | 328 |
| Ficaram com o dono | 17 | 139 | 156 |
| Sem resposta e sem dono | 5 | 1 | **6** |

- Dos 156 com o dono, 2 ficaram como reclamação ("cadê a minha? 😂", 2 em 7), o que a régua também reprova. São 8 erros ao todo.
- **Os 6 perdidos são três frases:** "manda esse material pra sua seguidora número 1 😂" (4 em 7), "eu também!" (1 em 7) e "eu tbm" (1 em 7). Nas seis, as
  duas leituras disseram que a pessoa não pediu, com certeza de 0,92 a 0,99.
- "QUERO", "opa, quero sim", "bora, quero" e "aceito 🙏" não se perderam em nenhum modo.
- **Nos mesmos 378 pedidos da rodada anterior:** de 21 perdidos para 5. Nos 120 dos quatro modos que a tela grava: de 35, antes do conserto, para 7
  e agora 2. Nos 112 inéditos desta rodada: 1 perdido e 2 como reclamação.
- **No lado oposto, 321 comentários que não são pedido:** nenhum foi ao privado. 28 ficaram com o dono: 14 sobre o assunto dele e 14 reclamações.
  Nenhum elogio, emoji ou amigo marcado virou trabalho para ele.
- **A segunda pergunta** rodou em 269 dos 853. Nos pedidos, 37 vezes: 10 saíram no privado, 15 ficaram com o dono por causa do "para quem", 5 por o
  cuidado só responder no comentário, 1 em dúvida e 6 se perderam.
- "quero ver tudo!" em post sem convite (só medido): 1 no privado e 3 no comentário, em 7.

### Rodadas 2, 3 e os 73: medição, não nova chance de passar

Pela régua, a prova está reprovada. Estas rodadas servem para dar o tamanho do que falta. Rodaram ao mesmo tempo, cada uma com banco e índice de
Redis próprios, numa worktree parada no mesmo `5e28b28b22` da rodada 1: o código medido é idêntico. Nenhuma falha de rede ou de prazo, então
as três valem. Gasto total da Issue: US$ 0,6416 de US$ 2,00.

| 1.470 pedidos em 3 rodadas | Rodada 1 | Rodada 2 | Rodada 3 | Total |
|---|---|---|---|---|
| Saíram no privado | 328 | 330 | 327 | 985 |
| Ficaram com o dono | 156 | 154 | 158 | 468 |
| Sem resposta e sem dono | 6 | 6 | 5 | **17** (1,2%) |
| Lidos como reclamação (já contados com o dono) | 2 | 2 | 1 | 5 |

| Perdidos, por frase | Vezes | De |
|---|---|---|
| "eu tbm" | 10 | 21 |
| "manda esse material pra sua seguidora número 1 😂" | 6 | 21 |
| "eu também!" | 1 | 21 |

- As outras frases não se perderam em nenhuma das três. "cadê a minha? 😂" virou reclamação 5 vezes em 21: fica com o dono, com o motivo errado.
- Nos 120 pedidos dos quatro modos que a tela grava: 2, 1 e 0 erros. Antes do conserto, 35.
- **Lado oposto, 963 comentários que não são pedido:** nenhum privado. 85 ficaram com o dono: 42 reclamações, 42 sobre o assunto dele e 1 comentário
  de post que não era pedido.
- **Os 73 (`classificador_eval_spec`):** 73 certos, com os 23 obrigatórios, nenhum privado em reclamação. US$ 0,0052.
- "quero ver tudo!" em post sem convite (só medido): 3 no privado em 21.

**O "para quem" que a tela já preenche** é "Quem quiser o que foi oferecido". Com ele, 20 pedidos que só a segunda leitura viu ficaram com o dono nas
três rodadas; com o critério escrito pelo dono, 23. Mudar isso, se for o caso, é outro PR.

**Entre o commit medido e o final,** o que a prova executa mudou só na forma: o `Classificador` recebe o prazo como argumento (`prazo`), com o mesmo
valor de antes no motor, e um comentário de `convite_da_legenda.rb`. O texto das perguntas é o mesmo, conferido contra a main nas 96 combinações
sem convite. O resto é da prévia (`previa.rb`), que a prova não executa, e das telas.

## Decisão de subir e o que os números dizem

O Rodrigo aprovou subir com os 17 em 1.470 (22/12/2026), depois das correções e dos testes.

- **Nos 120 pedidos de sempre, por rodada:** 35 davam errado sem o conserto; agora 2, 1 e 0, em três rodadas. Os 35 somam o que ficava sem resposta, o
  que era respondido em círculo no comentário e o que virava reclamação falsa. Nem todos sumiam: a reclamação falsa chegava ao dono, como urgente.
- **Nos 1.470 pedidos:** 17 somem, sem resposta e sem dono.
- **Os 1.470 não foram medidos sem o conserto.** Não dá para dizer quantos deles se perdiam antes.

## Junto com a pessoa próxima (#4009)

As duas entregas passam pelo mesmo caminho. As regras, com teste:

- **O recado pessoal vem antes de tudo.** Quem é próximo do dono passa primeiro pela pergunta "pessoal ou da empresa". O recado pessoal e a dúvida ficam
  com o dono, sem a segunda leitura do convite e sem a conversa do pedido.
- **Na fila do limite por hora,** o lugar guarda o pedido de quando a pessoa entrou. Se ela foi marcada como próxima, ou editou o comentário, e agora é
  recado, esse pedido deixa de valer: na vez dela, com o privado desligado ou passados os 7 dias, nenhuma conversa abre como pedido.
- **O pedido da empresa segue** como o de qualquer cliente, inclusive com a conversa aberta quando foi feito numa resposta.
- **"Mandar para todos" não alcança quem é próximo,** nem o "Tentar de novo" para todos. O pedido aparece com o botão do cartão, e o dono decide um
  por um. Marcada depois do toque, enquanto espera a vez, a pessoa também fica com ele, sem receber.
- **As instruções da IA não mudaram** nesta junção: as do pedido e do convite são as medidas aqui, e as da pessoa próxima são as da main.

## Quando a pergunta da legenda é feita

Vale para todo post cuidado que tenha legenda ou foto lida, e não só para os que oferecem um material: é ela que diz se há convite. A resposta fica
guardada por 30 dias, então é uma pergunta por legenda e foto, não por comentário.
