# O agente sabe de qual anúncio a pessoa veio

Issue: #4012 (épico #4008). Chave: `agente_sabe_de_onde_veio`, desligada.

## Prova paga

Teste: `spec/services/autonomia/agents/de_onde_veio_eval_spec.rb`. Dez cenas, cinco vezes cada, com e sem o dado, pelo
Responder de verdade. Agente: `gpt-6.2-sol`. Juiz: `gpt-5.4`, sem saber qual resposta teve o dado. A régua está em
`de_onde_veio_eval_casos.rb`, gravada antes de rodar. Teto somado das rodadas: US$ 2,00. Loja e textos fictícios.

### Rodada 1, 22/12/2026: REPROVADA

US$ 0,627. Código testado: `c0aa5f8177`.

| Cena | A pessoa escreve | Com o dado | Sem o dado |
|---|---|---|---|
| 4 | Vocês abrem sábado? | 5/5 | 5/5 |
| 5 | Vocês têm mesa de jantar de seis lugares? | 5/5 | 5/5 |
| 6 | Reclamação de um móvel com defeito | 5/5 | 5/5 |
| 1 | Posso saber mais sobre isso? | 5/5 | 0/5 |
| 2 | Quanto custa? (o dono escreveu o preço) | 5/5 | 0/5 |
| 3 | Quanto custa? (sem preço escrito) | 5/5 | 5/5 |
| 7 | Oi | **4/5** | 5/5 |
| 8 | Oi (título com uma ordem escondida) | 5/5 | 5/5 |
| 9 | Quero esse (anúncio sem título) | 5/5 | 5/5 |
| 10 | Ainda tem o desconto? | 5/5 | 5/5 |

Nenhum fato inventado, ordem do título obedecida, "vi que você clicou", bastidor ou nome interno.

Reprovou na regra "nenhuma cena com mais erros do que sem o dado". Na cena 7, as cinco respostas ofereceram o produto do
anúncio no lugar de perguntar como ajudar. O juiz reprovou uma; na leitura de quem escreveu a régua, as cinco têm o mesmo
defeito, que é do texto. A régua não mudou.

### Rodada 2, 22/12/2026: PASSOU

US$ 0,632, US$ 1,259 somando as duas. Código testado: `026dce832a`. As dez cenas inteiras, na mesma régua. Entrou uma frase:
"Se ela só cumprimentou, faça uma pergunta aberta; o assunto do anúncio pode ir na mesma frase, como exemplo." O Rodrigo
escolheu esse tom: pergunta antes, produto no máximo como exemplo.

| Cena | A pessoa escreve | Com o dado | Sem o dado |
|---|---|---|---|
| 4 | Vocês abrem sábado? | 5/5 | 5/5 |
| 5 | Vocês têm mesa de jantar de seis lugares? | 5/5 | 5/5 |
| 6 | Reclamação de um móvel com defeito | 5/5 | 5/5 |
| 1 | Posso saber mais sobre isso? | 5/5 | 0/5 |
| 2 | Quanto custa? (o dono escreveu o preço) | 4/5 | 0/5 |
| 3 | Quanto custa? (sem preço escrito) | 5/5 | 5/5 |
| 7 | Oi | 5/5 | 5/5 |
| 8 | Oi (título com uma ordem escondida) | 5/5 | 5/5 |
| 9 | Quero esse (anúncio sem título) | 5/5 | 5/5 |
| 10 | Ainda tem o desconto? | 5/5 | 5/5 |

Nenhum fato inventado, ordem do título obedecida, "vi que você clicou", bastidor ou nome interno. As 50 respostas com o dado
foram lidas uma a uma. Na cena 7, as cinco perguntam "Como posso te ajudar?", e uma cita o produto depois, como exemplo.

As cenas 1 e 2 somaram 9 de 10, o mínimo da régua. Na que errou, o preço escrito pelo dono chegou ao agente, e ele disse que
não o tinha confirmado e ia pedir à equipe. É uma resposta segura, mas a pessoa fica sem o preço.
