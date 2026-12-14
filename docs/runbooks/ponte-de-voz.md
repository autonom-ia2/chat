# Ponte de voz: o agente de IA nas ligações (#3530)

A ponte de voz é o processo que conecta o áudio de uma ligação do WhatsApp (o motor WAHA) à OpenAI Realtime quando o
agente de IA atende. Ela usa a mesma imagem e o mesmo código do web e do worker: `bin/ponte_de_voz`
(`Waha::Ligacoes::Ia::Servidor`). Em produção, roda como a unit `chatwoot-voz` de cada cor (blue e green), nas duas
stacks (hub2you e autonomia).

## Ligar numa stack

A ponte só sobe onde o env da stack (parâmetro SSM `/chatwoot/prod/env`) tem a linha `PONTE_DE_VOZ=on`. Sem essa
linha, a unit é criada mas não liga: nada de processo Rails a mais na t3.medium. A mudança vale a partir do próximo
deploy da stack. Ligar a variável é decisão do Rodrigo, que passa pela Orquestração.

## O que ela faz

- Lê os pedidos da fila `voz:comandos` (Redis). Quem enfileira é o `Waha::Ligacoes::AgenteAtendeJob`, que roda no
  worker. Cada ligação vira uma tarefa no mesmo processo, que aguenta dezenas de ligações ao mesmo tempo.
- Cada ligação mantém dois WebSockets abertos, um com o motor e outro com a OpenAI, durante toda a conversa.
- A ponte não recebe tráfego HTTP e não fica atrás do ALB.

## No deploy

| Momento | O que acontece |
|---|---|
| A green sobe | A unit `chatwoot-voz` é criada a partir da unit do worker: o mesmo `docker run`, com outro comando e até 30 min para parar. |
| Troca dos workers (`Switch Sidekiq workers to green`) | Primeiro a green recebe `enable` e `start --no-block` e o passo espera o log "ponte de voz no ar" dela (até ~3 min, `ligar_a_ponte_de_voz_da_green`, #3759). Só então a blue recebe `systemctl stop --no-block chatwoot-voz`. Assim a fila nunca fica sem ponte (antes eram ~48 s por deploy). Sem o sinal, ou com erro da AWS, o passo avisa e segue como antes; nunca para o deploy. |
| A blue recebe o SIGTERM | Ela para de pegar ligação nova na hora. Se já tinha tirado um pedido da fila, devolve o pedido para a green pegar. Depois, espera as ligações em curso terminarem. |
| Job `Desligar a blue` | Antes do `stop-instances`, espera a ponte da blue terminar (`esperar_a_ponte_de_voz`). Antes de terminar a mais antiga ainda ligada (o desligamento do deploy dela foi cancelado), espera a ponte dela também (#3759). |

**Sem ligação em curso, a ponte sai em menos de 1 s** depois do SIGTERM (medido: 0,5 s). A espera longa só acontece
quando há ligação em andamento.

### Quanto o deploy espera, no pior caso

- **O job `Deploy Green` (a trava do deploy) espera só a ponte da green subir** (~50 s, no máximo ~4 min). O SIGTERM da
  blue vai sem bloquear, e o próximo deploy não fica na fila por causa de ligação.
- **O job `Desligar a blue` espera até 30 min, contados da troca dos workers.** Ele já espera 5 min de janela de
  rollback antes de parar a blue, então o que sobra é no máximo **~25 min a mais**, quando há ligação longa em curso.
  O teto do job é 80 min (#3759): os 5 min fixos, mais a espera de um rollback (até 25 min) e a da ponte correm juntos,
  porque os 30 min contam desde a troca; a espera da mais antiga ainda ligada vem depois. Enquanto isso, a blue continua
  ligada e paga.
- **O docker dá 1.860 s (31 min) para a ponte sair, e o systemd dá 1.890 s.** A ponte encerra sozinha aos 30 min, antes
  desses dois limites.

### Se a espera passar do limite

- **Aos 30 min**, as ligações que ainda estiverem em curso são desligadas pela agente. O registro fica "encerrada" com
  `end_reason = agent_disconnected` e passa pelo fim ruim (`Waha::Ligacoes::Ia::FimRuim`, #3606): o cliente ouve a
  ligação cair, e a equipe recebe uma nota com o motivo ("o serviço de voz parou") e o próximo passo ("chame o cliente
  por escrito nesta conversa") e é avisada (motivo `ai_unavailable`). Ao cliente não vai texto fixo (R19).
- **Se a ponte for morta antes de encerrar**, por exemplo quando outro deploy, menos de 30 min depois, termina a
  instância antiga, ou quando o docker chega ao `SIGKILL`: a ponte não fecha o registro, e o sinal de vida da ligação
  (`voz:ligacao:viva:<id>` no Redis, renovado a cada 5 s, vale 20 s) para de ser renovado. O
  `Waha::Ligacoes::Ia::SemPonteJob` (a cada minuto) encerra no motor a ligação sem sinal e a leva ao fim ruim. Se o
  cliente desligar antes, o `StatusJob` fecha o registro, e o mesmo job manda o fim ruim pela falta da marca
  `ponte_fim` no registro. Entre a morte da ponte e o fim, o cliente fica em silêncio por até ~80 s.
  A escrita que estava no meio (emissão, proposta, chamar a equipe) não se perde (#3759): enquanto roda, ela fica no
  registro da ligação (`meta.escritas_em_andamento`), e antes do fim ruim (ou do turno de depois, se a ponte morreu
  esperando as ferramentas no fim) o `SemPonteJob` a passa para `resultados_tardios` como `incerta`. Ela nunca é refeita, e a equipe é chamada para conferir se o pedido entrou. A
  consulta (a cotação) não é gravada: o resumo (`ficou_por_fazer`) e o turno de depois já a fazem por escrito. Para
  conferir: `SELECT id, meta->'resultados_tardios' FROM calls WHERE meta->>'fim_ruim' = 'ponte_parou' ORDER BY id DESC LIMIT 5;`
- **Se a AWS falhar ao acompanhar a ponte** (limite de chamadas, falha passageira), a espera tenta de novo a cada 10 s até
  o prazo, e a blue não para antes. O log mostra só o código do erro (por exemplo `ThrottlingException`), nunca a
  mensagem crua, que traz o ARN de quem chamou (#2032). Se o erro não passar, a blue para no fim do prazo (2.000 s de
  relógio desde o começo da espera, mesmo com chamada lenta), quando a ponte já encerrou as ligações sozinha. Um erro
  que não passa nunca (permissão do SSM, agente do SSM fora do ar na blue) custa esses ~33 min em todo deploy com a
  ponte ligada: o aviso com o código aparece no job, e quem corrige é a infraestrutura.
- **Com a ponte desligada** (sem `PONTE_DE_VOZ=on` no env da stack), o job `Desligar a blue` lê o env no SSM e para a
  blue sem esperar, sem chamar a blue: não há ponte nela. O valor do env não vai ao log. Se não conseguir ler o env, ele
  espera a ponte como se estivesse ligada, para não cortar uma ligação em curso. Ao desligar a chave com ligações da agente
  em curso, o próximo deploy não as espera: desligue fora do horário de ligações, ou espere 30 min antes do deploy.
- **Se a ponte da blue não terminar dentro do prazo do job `Desligar a blue`**, aparece o aviso "A ponte de voz da blue
  não terminou a tempo", e a instância para assim mesmo. As ligações que sobraram caem como no item anterior.

- **Se o deploy falhar depois da troca dos workers**, a limpeza dá `stop --no-block` na ponte da green e depois
  termina a green. Uma ligação que a green pegou nesse intervalo cai sem que a ponte feche o registro: quem fecha é o
  `SemPonteJob` (ou o `StatusJob`, se o cliente desligar antes), e o cliente e a equipe recebem o fim ruim.

## Rollback

- O rollback trata a ponte junto com o worker: a da cor que sai recebe `stop --no-block` e termina as ligações dela,
  e a da cor que volta recebe `start --no-block`.
- Se a cor que volta ainda estiver drenando, porque o rollback veio menos de 30 min depois do deploy, a ponte dela só
  religa quando as ligações antigas acabarem.
- Enquanto isso, nenhuma ponte pega ligação nova. **As ligações tocam só para a equipe**, como se o agente não
  atendesse, e o pedido vence em 3 min.
- Ligar ou parar a ponte nunca derruba o deploy nem o rollback (`|| true`): sem ponte, a ligação continua tocando para
  a equipe.

## Ligar, desligar e conferir

- **Desligar o agente nas ligações de uma conta:** tirar a flag `agente_de_voz` da conta. Na hora, as ligações voltam
  a tocar só para a equipe.
- **Parar a ponte numa instância:** `sudo systemctl stop chatwoot-voz.service`. Isso bloqueia enquanto houver ligação
  em curso (até 30 min).
- **Estado:** `systemctl status chatwoot-voz.service` e `journalctl -u chatwoot-voz.service`.
- **Logs no CloudWatch:** log group `/chatwoot/prod/app`, stream `chatwoot-voz/<ID do container>`. As linhas da ponte
  começam com `[voz]`.

## GPT-Live por conta (#3659)

A ponte tem dois motores de voz. A escolha é por ligação, pela flag `agente_voz_live` da conta:

- **Sem a flag (padrão):** OpenAI Realtime, como sempre.
- **Com a flag:** GPT-Live (`gpt-live-1.1`). As ferramentas do agente rodam num backend (`gpt-6-sol`), a voz é `bossa`
  (feminina) ou `tempo` (masculina), e a saudação é um clipe gravado uma vez por agente e guardado no Redis por 30
  dias (chave `voz:saudacao:<conta>:<agente>:<resumo>`). Mudou o texto da saudação, a voz, o nome ou o sotaque do agente, a
  próxima ligação grava outro clipe enquanto o telefone toca (cerca de 8 s; se não der tempo, essa ligação segue
  tocando para a equipe e a seguinte já encontra o clipe pronto). Para gravar de novo um clipe que saiu ruim, mudar
  o texto da saudação do agente (um ponto a mais basta) ou apagar a chave dele no Redis.
- **Voltar para a Realtime:** tirar a flag da conta. Vale a partir da próxima ligação; a que está em curso termina no
  motor em que começou.
- **Custo:** o Live cobra por minuto de sessão (aparece em Gestão de IA como `gpt-live-1.1`, recurso `agente_voz`), e
  o backend por token (`gpt-6-sol`). Os preços ficam em `Crm::Ai::PricingDaVoz` e `Crm::Ai::Pricing`.
- **Sotaque (#3662):** escolhido na gaveta "Ligações" do agente (só aparece com a flag), gravado em
  `config.calls.sotaque` do agente (`{ "modo": ..., "escolhido": ... }`). Três modos: `padrao` (o paulistano da
  capital), `escolher` (Beta: um dos 9 sotaques de `Autonomia::Agents::Voz::Sotaque::ESCOLHIVEIS`) e `ddd` (Beta: o
  sotaque da região de quem está na ligação, pelo DDD do contato, mapa em `Autonomia::Agents::Voz::SotaquePorDdd`).
  No `ddd`, contato sem telefone visível (`@lid`), número de fora do Brasil, São Paulo capital/litoral e DDD sem
  sotaque (DF, MT, MS, TO e Norte) ficam no padrão. Voz masculina: sempre o padrão. O sotaque é decidido uma vez por
  ligação; no `ddd` cada região tem o seu clipe de saudação, gravado na primeira ligação de lá. Sem a flag, o modo
  gravado não faz nada.
- **Nos logs:** as linhas `[voz]` são as mesmas. Erro do Live aparece como `[voz] OpenAI call=<id> code=<código>`. Instrução
  grande demais para o Live (16.384 tokens) não derruba a ligação: as mensagens antigas, o contexto e, se preciso, o
  maior bloco da base saem da voz, que delega ao backend (ele recebe tudo). Aparece como
  `[voz] instrução do Live cortada call=<id> {…} bytes=<n>` (#3673).
- **O que chega no WhatsApp durante a ligação (Live):** texto longo vai em partes de até 1.050 bytes, até 8.000
  caracteres; imagem vira uma descrição curta pelo leitor de mídia (o mesmo da conversa por texto, com o teto do dia
  dele). Sem leitor de mídia, a agente só fica sabendo que chegou uma imagem e pede ao cliente para contar (#3673).
  Foto, arquivo ou áudio que ainda vai ser lido (o documento leva até ~20 s): a agente diz na hora que chegou e que vai
  ver, e enquanto a leitura roda o vigia da espera não deixa a linha calada mais de ~6 s; passados 10 s, ela diz que
  está demorando um pouco. Quando termina, ela vai direto ao que viu, sem repetir que chegou (#3711). Sem log novo: o
  `[voz] chegou na ligação` continua saindo quando a leitura termina.
- **Quando o Live não dá, a Realtime atende (#3673):** o Live que não abre (o `api_base` da conta sem o Live, por
  exemplo), recusa a sessão por um motivo que não é da conta (modelo sem acesso), ou não tem a saudação gravada a tempo
  (15 s, na primeira ligação de uma agente ou, no sotaque `ddd`, de cada região) não deixa o cliente sem atendimento:
  a mesma ligação, ainda tocando, sai pela Realtime, sem o sotaque (ele é só do Live). O clipe continua sendo gravado
  para as próximas. Sem crédito e chave inválida seguem para a equipe, como antes (a Realtime falharia igual). Aparece
  no log como `[voz] GPT-Live caiu para a Realtime call=<id> motivo=<motivo>` e fica no `meta` da ligação
  (`live_caiu_para_realtime`). Para contar:
  `SELECT meta->>'live_caiu_para_realtime' AS motivo, count(*) FROM calls WHERE meta ? 'live_caiu_para_realtime' GROUP BY 1;`
- **O contratado com instrução de voz atende só no Live (#3642):** a Bia e o Justos com o voz.md delegam ao backend do
  Live, que a Realtime não tem. Na conta sem a flag `agente_voz_live`, a gaveta mostra "preparando" e o cartão não
  promete a agente. Quando o Live não dá numa ligação dele, a ligação não cai para a Realtime: segue tocando para a
  equipe. Aparece no log como `[voz] GPT-Live não deu, a ligação segue para a equipe call=<id> motivo=<motivo>` e fica no
  `meta` (`live_nao_deu_tocou_para_a_equipe`). Para contar:
  `SELECT meta->>'live_nao_deu_tocou_para_a_equipe' AS motivo, count(*) FROM calls WHERE meta ? 'live_nao_deu_tocou_para_a_equipe' GROUP BY 1;`

## Variáveis

- `AGENTE_VOZ_MODELO` (opcional, parâmetro SSM `/chatwoot/prod/env`): o modelo Realtime. O padrão é
  `gpt-realtime-2.1`, e o preço de cada modelo fica em `Crm::Ai::PricingDaVoz`. Não muda o modelo do GPT-Live, que é fixo no código
  (`Autonomia::Agents::Voz::SessaoLive`).
- `C2Y_CALLS_WS_SECRET`: o mesmo segredo que o painel já usa para abrir o áudio do motor.
- **Caixas da API oficial (#3759):** a agente atende pela porta oficial (serviço do fork waha-c2y, `c2y/porta-oficial`),
  com a flag `voz_porta_oficial` na conta (além da `agente_de_voz`) e as ligações ligadas na caixa. Variáveis do painel:
  `PORTA_OFICIAL_URL` (o endereço da porta: na VPS Hub2You, `https://porta-oficial.autonomia.site`, atrás do Traefik;
  o áudio usa o mesmo endereço, em `wss`), `PORTA_OFICIAL_API_SEGREDO` e `PORTA_OFICIAL_AUDIO_SEGREDO` (32+ caracteres cada, os mesmos
  `PORTA_API_SEGREDO` e `PORTA_AUDIO_SEGREDO` da porta, diferentes entre si) e, opcional, `PORTA_OFICIAL_SESSAO` (o
  `PORTA_SESSAO` da porta; padrão `porta-oficial`). Sem elas, a ligação da API oficial toca só para a equipe. Na API
  oficial a agente começa a atender no máximo aos 15 s de toque (a Meta derruba a ligação não atendida), e quem toca "Atender"
  enquanto ela está atendendo recebe o aviso de que a ligação já foi atendida ("Recusar" não derruba o atendimento dela).
- **A chave da OpenAI é sempre a da conta** (integração "IA do CRM"). Conta sem chave própria não tem agente nas
  ligações, e a chave da plataforma nunca é usada.

## Recursos

A ponte é mais um processo Rails por instância (memória parecida com a do worker). Ela fica parada esperando a fila
quando nenhuma conta tem a flag ligada.
