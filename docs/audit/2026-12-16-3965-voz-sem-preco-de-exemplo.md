# voz.md sem preço de exemplo (#3965) — 16/12/2026

**Por quê.** Num teste de voz com outro agente, o GPT-Live disse ao cliente o preço do exemplo da instrução, sem chamar a
ferramenta de cotar. Sem os números e com a regra explícita, as 4 cotações seguintes vieram da ferramenta. Não há caso
conhecido com a Bia ou com o Justos.

**O que saiu.** Justos: preço à vista, número de parcelas, valor da parcela e o desconto como fala pronta (seção 2).
Universal: cobertura em dólares (seção 2), faixa de preço, cobertura e preço do plano recomendado (seção 4). No lugar,
a descrição da fala, com as mesmas regras (centavos, "cerca de", sem arredondar, total de todos).

**O que entrou.** "Enquanto o backend não devolver o preço nesta ligação, não existe preço", com a exceção da cotação que
já está na conversa e ainda vale, para não contrariar a retomada (#3759). Valor de cobertura pode vir do backend antes do
preço (`coberturas_dos_planos`). Na seção 9, preço deixou de poder vir "deste texto".

**O que ficou.** Regras do produto: cerca de dez por cento à vista (Justos, seção 3), setenta por cento da FIPE para
leilão, prazos e quilômetros do teste.

**Fora deste PR.** O bloco comum a todos os agentes de voz (`Voz::Instrucao::BLOCO`) tem um valor de exemplo solto, para
ensinar a falar por extenso. Vale para todo agente, então muda à parte.

**Tokens** (o200k_base, o do Live): Justos 4.218 → 4.272; Universal 4.023 → 4.074. O teto da ligação é conferido por
`spec/services/autonomia/agents/voz/instrucao_spec.rb` ("cabe sem corte").

**Não feito.** Nenhuma ligação de teste com IA paga: depende de OK e teto do Rodrigo.
