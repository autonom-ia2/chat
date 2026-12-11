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

## Prova curta no GPT-Live (11/12/2026, 5 sessões, 198 s; US$ 0,19 de um teto de US$ 0,50)

Roteiro fora do repositório, com as mensagens exatas do motor, a voz `bossa` a 16 kHz e um backend `gpt-6-sol` com duas
ferramentas de mentira (consultar a base e encerrar a ligação). Empresa e cliente fictícios.

| Ponto | Resultado |
|---|---|
| Saudação tocada por nós (6,5 s de sessão com a entrada muda) e o aviso `saudou` | Passou. A agente não falou antes da pergunta, não repetiu a saudação e respondeu à pergunta seguinte. |
| `session.instructions.append` faz a agente falar | Passou. A pergunta do silêncio, o comentário do que chegou no WhatsApp e a despedida saíram de 1,3 a 1,7 s depois do pedido. O aviso `saudou`, que só informa, não gerou fala. |
| `session.thinking.append` informa sem falar | Passou. 5 s sem fala depois do contexto; o comentário pedido em seguida usou o que tinha chegado. |
| Transcrição do cliente com silêncio ou ruído | Nenhuma em 8 s de silêncio nem em 5 s de ruído (RMS ~450). As três falas do cliente foram transcritas. |
| Despedida do cliente: a ordem e o encerrar | Com a primeira redação da regra ("quando se despedir, delegue"), a voz se despediu e **não delegou** (2 de 2): a ligação só cairia pelo silêncio. Com a redação que segue a ordem do Live ("delegue o encerramento antes de responder, e diga a despedida enquanto ele encerra"), delegou (2 de 2): delegação, fala da despedida 0,1 a 0,4 s depois, pedido de encerrar 0,5 a 0,9 s depois da delegação. |
| O que a voz faz com a resposta do backend depois de encerrar | Nada: o backend respondeu "ligação encerrada" e a voz não disse mais nada. |
| Atraso da transcrição do cliente | Cada pedaço chegou de 0,5 a 0,7 s depois do áudio; o primeiro, até 2,4 s depois de o cliente começar. `start_ms` e `end_ms` seguem o tempo da sessão. |

Colchão da fala (medido nos registros das provas de 10/12 e conferido nestas): entre dois pedaços de saída com voz, 100 ms
na mediana, 173 no p95, 263 no p99. Simulando a fila da ponte em 177 falas: com 100 ms de colchão, 79% das falas têm
pausa no meio da voz; com 200 ms, 43%; com 300 ms, 23%; com 400 ms, 15%. Ficou em 300 ms (200 ms a mais de latência no
começo de cada fala). A medida é da rede de onde as provas rodaram; na de produção deve ser menor, e o número é uma
constante (`MotorDeVoz::Live::COLCHAO_MS`).

## Ainda não provado

- A regra da despedida passou com uma só frase de despedida do cliente ("obrigado, tchau"). Se a voz não delegar, a
  ligação cai pelo silêncio (pergunta em ~10 s, despedida e desliga em ~20 s).
- Um pedaço atrasado da transcrição do cliente conta como fala nova e pode adiar o desligar. Nas provas, todos chegaram
  antes de a agente tomar a vez.

## Riscos aceitos, para a ligação de teste e o PR D

- Instrução acima do limite do Live (16.384 tokens): a sessão é recusada e a ligação toca para a equipe.
- A cauda de 1,5 s atrasa o desligar depois da despedida e o começo da contagem do silêncio.
- O cliente que fala por cima da despedida ("aham", "tchau") desarma o encerramento: a ligação só fecha quando a agente
  delegar de novo ou pelo silêncio. É o lado seguro: nunca desligar na cara de quem falou.
- O que o cliente diz enquanto a saudação toca se perde.
- O "cliente falou" chega atrasado (a transcrição): a pergunta do silêncio pode sair com o cliente começando a falar.
- "O cliente falou" depende da transcrição chegar: ligação com ruído que o Live não transcreve pode terminar como "sem
  som".
- Texto do WhatsApp acima de 1.200 caracteres chega cortado à agente; imagem não é enviada ao Live.
- A flag fica na posição 8 de `feature_flags_ext_3` (reservada pela Orquestração). A 7 é da `conectar_whatsapp_novo`
  (#3651): a entrada dela vai copiada aqui, igual à do PR dela, para os bits não trocarem se este entrar antes.
