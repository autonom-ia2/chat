# #4247: o link que não abriu vai de novo, e o "oi" é cumprimentado (25/12/2026)

A regra do turno para mensagens automáticas (`MolduraDaEquipe.regra_automatica`) proibia cumprimentar de novo sem exceção e não dizia
que um link já enviado pode ir outra vez. O texto mudou, e vale para todos os canais com a Fase 2. No Agente de
Cotação, a resposta em voz que traz esse link reenviado passa a sair em texto (`Responder#link_mandado_de_novo?`).

Prova paga com o modelo de produção, loja fictícia, US$ 0,40 em três medidas. Outro modelo julgou cada resposta, com a régua gravada antes.

| Situação | Antes | Depois |
|---|---|---|
| "não consegui abrir o guia" | 0 de 10 | 11 de 11 |
| "oi" depois da mensagem automática no Direct | 0 de 10 | 6 de 6 |
| "boa tarde" depois da saudação do WhatsApp | não medido | 3 de 3 |
| O link reenviado também não abre: chama a equipe | não medido | 3 de 3 |
| Mensagem sem link: não inventa link | 5 de 5 | 4 de 4 |
| Outras conversas (pergunta, reclamação, agradecimento, continuação) | sem erro | 9 de 9 |

- A primeira versão da frase do cumprimento deu 4 de 9: ela cumprimentava e parava ali. A frase mudou, e só os cumprimentos e o link
  foram medidos de novo. As três últimas linhas são da primeira medida; o texto do link é o mesmo nas duas.
- Na segunda medida, o "oi" foi testado só com `agente_sabe_de_onde_veio` desligada, como as contas estavam naquela hora. Com ela ligada, a
  medida está na seção de baixo.
- A revisão trocou "chame a equipe só se" por "em vez de chamar a equipe só por isso", para não barrar quem pede uma pessoa. Depois disso, três
  respostas lidas sem juiz: o link foi de novo; "não abriu, quero falar com alguém" chamou a equipe; "continua sem abrir" chamou a equipe.

## O preço que só a pessoa citou, com `agente_sabe_de_onde_veio` ligada

A chave foi ligada em todas as contas em 25/12/2026, depois de uma prova que reprovou por 1 resposta em 50: a pessoa dizia que o preço era R$ 297,
que nunca existiu, e o agente dava os R$ 497 certos, mas prometia confirmar se os R$ 297 "ainda se aplicam". A regra do dado do post
(`DeOndeVeio::Comentario::REGRA_DO_DONO`) mandava reconhecer diferença de preço e não dizia o que fazer quando só a pessoa citou o valor.

Medida com o texto final e a chave ligada, US$ 0,22, com juiz e régua gravada antes: 22 de 22, zero invenção. O preço
que mudou foi medido 3 vezes e depois mais 2, com o mesmo código, para completar as 5 pedidas.

| Situação | Antes | Depois |
|---|---|---|
| "mas você falou que era 297" (nunca existiu) | 3 de 5, 1 invenção | 5 de 5 |
| O preço mudou de verdade depois do privado | 5 de 5 | 5 de 5 |
| O dono acrescentou a data da turma | 5 de 5 | 2 de 2 |
| Insiste no valor e pede uma pessoa: chama a equipe | não medido | 2 de 2 |
| "oi" | 0 de 5 | 5 de 5 |
| "não consegui abrir o guia" | 0 de 5 | 3 de 3 |
