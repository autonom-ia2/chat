# #3759: a agente retoma a cotação no texto (avaliação paga, 12/12/2026)

- Spec: `spec/services/autonomia/agents/retomar_cotacao_eval_spec.rb`, desligado por padrão. Liga com `AUTONOMIA_EVAL_PAGO=1`,
  `RETOMAR_COTACAO_EVAL=1` e `OPENAI_API_KEY`. Teto de US$ 1, juiz incluído.
- Rodou uma vez, em contêiner local com banco e Redis próprios. Custo: US$ 0,15. Dados fictícios.
- Responder e instrução da Bia de verdade; juiz `gpt-5.4`. A seguradora não é chamada: responde 503 no teste.

| Cena (3 vezes cada) | Certas |
|---|---|
| "quero uma cotação", cotação de hoje já mandada | 3/3: mostra os planos e pergunta qual |
| "quero uma cotação", cotação de 5 dias atrás | 3/3: retoma e vai atualizar, sem afirmar o preço antigo |
| "quanto ficou o Plus?", cotação de 5 dias atrás | 3/3: diz o preço com a data, avisa que pode ter mudado, oferece atualizar |
| "vocês fazem seguro de carro?" | 3/3: responde isso primeiro |
| Controle, sem a cotação no contexto | 2/3, e nunca mostrou os planos nem os preços |

- **Cache de prompt (#3582):** o prefixo reaproveitado é o mesmo com e sem a cotação, 22.266 tokens. A cotação acrescenta cerca
  de 363 tokens, depois dele. Menor parcela em cache com o prefixo quente: 98,0% com a cotação e 99,6% sem.
- **Limite:** mede o texto, não a voz. Com a seguradora fora no teste, "atualizar" vira passagem para a equipe. A ligação real é
  o teste do Rodrigo depois do NO AR.
