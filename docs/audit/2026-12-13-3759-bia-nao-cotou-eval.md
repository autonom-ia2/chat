# #3759 — a agente contratada disse "vou cotar" e não cotou (13/12/2026)

Registro da medida e da decisão. Sem dado de cliente: a cena é a de uma conta de teste, com nomes e números trocados.

## O que aconteceu (ligação de teste 9, 12/12)

O cliente tinha uma cotação antiga. Na ligação, disse que era outra viagem e deu os dados. A agente de voz (GPT-Live)
repetiu os dados pedindo confirmação; o "pode sim" do cliente caiu no meio da fala dela; ela terminou com "vou incluir
umas opções anuais... vou cotar aqui com a seguradora, fica comigo" e **não delegou** ao backend (no Live, quem chama a
ferramenta é o backend a quem a voz delega). O cliente disse "tá bom", a linha ficou ~16 s calada, e o vigia do
silêncio perguntou duas vezes se o cliente estava ouvindo. O turno de depois da ligação terminou `nada_a_dizer`: o
cliente ficou sem cotação.

Pelo registro (SQL só leitura): uma delegação só, logo antes da confirmação; o backend respondeu sem chamar ferramenta
(pediu a confirmação, como manda a descrição da ferramenta de cotar); nenhuma delegação depois do "pode sim".

## Medida no Live (harness local com a ferramenta de cotar falsa, ~5 s de espera)

Cena da ligação 9 com a instrução real (dump da instrução de voz e do backend gerado pelo próprio código, conta de
teste). "Antes" = instrução sem o bloco da retomada da cotação (#3820); "depois" = main. O cliente fala por cima ("Isso
mesmo, pode sim." 0,8 s depois de a agente dizer a idade) e depois "Tá bom.".

| Rodada | Instrução | Aviso da vez | Cotou | Delegações |
|---|---|---|---|---|
| cliente espera a vez | depois | — | sim | 2 |
| por cima 1 | antes | — | sim | 2 |
| por cima 2 | antes | — | sim | 2 |
| por cima 1 | depois | — | **não** | 1 |
| por cima 2 | depois | — | **não** | 1 |
| por cima | depois | só o estado como dado | **não** (inventou "a seguradora tá respondendo") | 1 |
| por cima | depois | com o que fazer | sim (o aviso não precisou sair) | 2 |

Leitura: a falha reproduz no Live quando a confirmação vem em dois tempos e o "sim" cai no meio da fala. Antes 2/2
cotou, depois 0/2; N pequeno, inconclusivo sobre o #3820 ser a causa (antes também confirma em dois tempos; no depois,
o backend mencionou os anuais nas 3 falhas).

**A causa de estrutura** (o que o backend devolveu na primeira delegação): só a confirmação ("…Está certo?"). A
descrição da ferramenta de cotar dizia "chame só depois de o cliente confirmar", contra a instrução escrita do
contratado ("não peça confirmação dos dados antes de cotar"). A voz delegava antes de confirmar, o backend devolvia a
pergunta e a cotação dependia de uma segunda delegação, que a voz não fazia quando o "sim" vinha por cima.

**O conserto (decisão do Rodrigo: as mesmas regras do texto, adaptadas à voz), base com o #3839:** com destino, datas
e idades, a voz delega a cotação na hora, sem confirmar os dados, e diz só a frase curta de espera; os dados aparecem
na apresentação, e uma correção gera outra cotação. O backend cota sem pedir confirmação; a ferramenta pede "os dados
completos". Uma delegação só. Primeiro medido com eco dos dados na frase de espera (vetado: gasta sem ganho):

| Quando o cliente confirma | Cotou | Delegações | Pior silêncio (fim dos dados → preço) | Fim dos dados → preço falado |
|---|---|---|---|---|
| por cima, no começo da repetição dos dados | 3/3 | 1 | 2,6 / 4,1 / 4,9 s | — |
| por cima, no meio | 3/3 | 1 | 4,1 / 4,7 / 5,8 s | — |
| por cima, no fim (a ligação 9) | 2/2 | 1 | 1,7 / 4,5 s | 9,3 s |
| esperando a vez | 4/4 | 1 | 2,9 / 3,9 / 4,3 / 6,1 s | 9,8 a 10,4 s |

Final, sem eco:

| Quando o cliente fala | Cotou | Delegações de cotação | Pior silêncio | Fim dos dados → preço falado |
|---|---|---|---|---|
| por cima da frase de espera (1 de 3 caiu por cima; nas outras ela já apresentava) | 3/3 | 1 | 3,0 / 4,5 / 4,8 s | 9,3 a 9,7 s |
| esperando a vez | 2/2 | 1 | 2,6 / 3,8 s | 8,9 / 9,1 s |

Sem pergunta de confirmação, não há mais "sim" a cair por cima: o caso da ligação 9 deixa de existir.
Hoje, por cima no fim: 0/2 (acima). A variante que mantém a confirmação antes de delegar (V-A) cotou 1/1, mas com duas
delegações e 5,7 s de silêncio (N = 1, sem orçamento para mais). Nenhum "cê tá me ouvindo?" nas rodadas da V-B.
A V-B cota antes do "sim", como o texto da Bia já faz: o cliente ouve os dados e corrige, e uma correção gera
outra cotação. Gasto total da medida: US$ 3,00 do teto de US$ 3,50.

Resumo da ligação com o campo novo `ficou_por_fazer` (modelo do resumo, 3 cenas × 3, ~US$ 0,006):

| Cena | Esperado | Resultado |
|---|---|---|
| ligação 9 | o que ficou por fazer, com os dados | 3/3, com destino, datas, idade e os anuais |
| a agente cotou e mandou por escrito | vazio | 3/3 vazio |
| o cliente vai ver as datas e chamar depois | vazio | 3/3 vazio |

## O que mudou

1. **A vez é da agente** (Ponte, só no GPT-Live): o cliente terminou de falar há 2,5 s (≈4 s depois da última
   palavra), a agente não falou nem delegou desde então e nada está com o backend → a agente recebe um aviso com o
   estado e o que fazer em cada caso. Uma vez por fala do cliente. Só o estado como dado não bastou na medida.
2. **O que ficou por fazer** (resumo → turno de depois): o resumo ganha `ficou_por_fazer`; o turno de depois faz por
   escrito (ver, cotar, consultar) ou diz que a equipe manda, e a equipe recebe a nota. Nunca `nada_a_dizer` com uma
   promessa em aberto. Quem decide o que ficou por fazer é o modelo do resumo (sem regex), com a saída "vazio".
3. **Cotação numa delegação só** (voz.md da Bia, instrução do backend na voz, descrição da ferramenta de cotar): a
   voz não pede confirmação dos dados, como no texto (7.5 da Bia, 7.3 da Justos). A Justos já não confirmava.
4. **Rastro no log**: delegou, backend respondeu, ferramentas pedidas (só nomes), a vez é da agente.

## Limites conhecidos

- O aceite por cima sem nenhuma fala do cliente depois não gera o aviso (a fala da agente que segue apaga a marca);
  segura a pergunta do silêncio aos 10 s, e o turno de depois cumpre por escrito.
- Sem a chave da OpenAI da conta, o resumo não roda e `ficou_por_fazer` não existe.
- Falso positivo possível do aviso quando o cliente pede um tempo ("deixa eu ver aqui") e a agente, com razão, espera:
  a medir.
