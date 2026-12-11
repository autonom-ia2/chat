# Segundo motor de voz: GPT-Live por conta (#3659; Part of #3475)

A ligação atendida pelo agente de IA ganha um segundo motor de voz, `Waha::Ligacoes::Ia::MotorDeVoz::Live`, escolhido
por ligação pela flag de conta `agente_voz_live`. Sem a flag, a ligação sai pela Realtime, como antes. Depende do
contrato do motor trocável (#3656 / PR #3657).

## As quatro decisões (o que o Live não diz e a Ponte espera ouvir)

1. **Onde a fala começa e termina.** A saída do Live é contínua, com o silêncio junto. `FalaContinua` deixa passar só a
   fala (energia acima de 300 RMS; 1,5 s de silêncio fecham a fala) e cada fala ganha um número.
2. **Quando o cliente fala.** O Live não tem aviso de voz: a transcrição do cliente é o sinal. O `comecou_a_falar` sai
   com `:sem_cortar` (quem para de falar é o modelo; a fila da agente não esvazia). O `parou_de_falar` sai depois de
   1,5 s sem transcrição nova, ou quando a agente toma a vez.
3. **Quando a resposta termina.** As ferramentas pedidas pelo backend saem juntas, quando a resposta dele termina, e
   rodam ao lado da leitura (`sem_esperar`): a agente segue falando. Devolvida a última saída, o backend segue sozinho.
   A despedida pedida pela Ponte termina no fim da fala seguinte da agente.
4. **A saudação.** Um clipe gravado na voz do agente (`SaudacaoGravada`, sessão curta do Live, guardado 30 dias no
   Redis por agente e texto). Enquanto toca, a sessão recebe silêncio; ao fim, o modelo fica sabendo o que foi dito.

## Custo

- Live: US$ 0,05 por minuto de sessão (`Crm::Ai::PricingDaVoz`), contado pelos avisos de uso da própria sessão e, no
  fim, pelo relógio. Backend das ferramentas (`gpt-6-sol`, esforço baixo): por token. Os dois caem no
  `Crm::Ai::UsageRecorder` com a feature `agente_voz`.
- A gravação da saudação é cobrada uma vez por texto (alguns segundos de sessão).

## Validação

- Rubocop (Ruby 3.4.4) nos arquivos alterados: sem ofensa nova. As duas que sobram em
  `app/services/crm/ai/pricing_da_voz.rb` já existiam na base.
- Roteiro em Ruby puro (sem Rails, sem rede) com a lógica do motor, da fala contínua, do backend e do uso: 60+
  conferências, todas passam. O rspec só roda na CI.
- `/code-review` e Codex no diff inteiro. Corrigido: o backend recebia o aviso "você não executa ferramentas"; a rodada
  com a ferramenta de encerrar ficava sem conclusão; o encerrar depois da ferramenta ignorava o que aconteceu enquanto
  ela rodava (cliente falou, despedida dita); a despedida armada no meio de uma fala; clipe curto demais guardado.

## Não provado (nenhuma chamada paga foi feita neste PR)

- `session.instructions.append` fazendo a agente falar na hora (pergunta do silêncio, despedida, aviso de mensagem no
  WhatsApp) e `session.thinking.append` (contexto sem fala): vêm da documentação, não das provas.
- A saudação tocada por nós com a entrada muda, seguida do aviso ao modelo.
- A linha do tempo de `end_ms` na transcrição do cliente. Sem ela, um pedaço atrasado da transcrição conta como fala
  nova: pode adiar o desligar depois da despedida (a ligação cai pelo silêncio, ~20 s depois).

## Riscos aceitos, para a ligação de teste e o PR D

- Instrução acima do limite do Live (16.384 tokens): a sessão é recusada e a ligação toca para a equipe.
- "O cliente falou" depende da transcrição chegar: ligação com ruído que o Live não transcreve pode terminar como "sem
  som".
- Texto do WhatsApp acima de 1.200 caracteres chega cortado à agente; imagem não é enviada ao Live.
- A posição da flag (bit 7 de `feature_flags_ext_3`) é provisória até a reserva.
