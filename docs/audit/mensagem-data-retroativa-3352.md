# Mensagem gravada com data antiga sumia do histórico (#3352)

## Causa
A busca das mensagens anteriores (`MessageFinder#messages_before`) filtra pelo número e ordena pela data. Mensagem gravada
depois com a data original tem número novo e data antiga, e nunca entra na página certa. Gravam assim a campanha registrada
depois da resposta (`CampaignJourney::SentMessageRecorder`) e o histórico importado (`Whatsapp::HistoryMessageService`).

## Decisão
O painel pede `by_date=true` e o servidor pagina pela mesma chave da ordem: data e, no empate, número da mensagem de
referência (`ConversaCanal::MensagensPorData`). Vale ao abrir a conversa, ao rolar, no link da busca e na conversa lida no
card do CRM.

Quem manda só `before` ou `after` recebe a consulta de antes, sem mudança. Trocar para todos quebraria o aplicativo: ao
abrir um resultado da busca, ele pede `before` = número + 1 para incluir a própria mensagem. Se a de número seguinte for uma
campanha com data antiga, a resposta procurada ficaria de fora. A citação do painel também pede números aproximados (±100) e
continua na busca por número.

| Pedido com `by_date` | O que vale |
|---|---|
| `before` é uma mensagem da conversa | As 20 anteriores a ela pela data |
| `after` e `before` são da conversa, em ordem | Da primeira, inclusive, até a segunda |
| Referência de fora da conversa, inexistente ou intervalo invertido | Busca por número |
| Sem `before` nem `after` | As 20 últimas pela data, com o número no empate |
| Só `after` | Busca de antes, pelas de número maior |

Painel novo com servidor antigo: o parâmetro é ignorado. Painel antigo com servidor novo: nada muda.

Na volta da conexão, o painel recebe as de número maior que a última que tinha. A que tem data anterior à primeira carregada
fica para a rolagem, se ainda houver histórico. Antes ela ia para o topo, virava a referência da rolagem e escondia as do
meio. É a mesma regra do aviso de atualização (#3346). A conversa aberta depois que o painel
notou a queda, cuja busca falhou, recebe as 20 últimas inteiras, como antes.

## Desempenho
Sem índice novo. Medido num Postgres 16 temporário, com dados inventados (3 milhões de mensagens) e os índices do schema que
servem à consulta:

| Conversa | Posição | Por número | Por data |
|---|---|---|---|
| 30 a 300 mensagens | todas | até 4 ms | até 1,3 ms |
| 22 mil | última página aberta | 0,7 ms | 0,7 ms |
| 22 mil | meio | 450 ms | 0,8 ms |
| 202 mil | meio | 381 ms | 0,1 ms |
| 7,5 mil, toda recente | fim do histórico (menos de 20 anteriores) | 1,4 s | 1,4 a 1,9 s |
| 2,1 mil, quase toda importada | última página aberta | 113 ms | 134 ms |

O pior caso (fim do histórico de uma conversa grande e recente) já existe hoje, com o mesmo plano: o banco percorre o índice
de data inteiro. No link da busca, com 30 ou 800 mensagens no intervalo, a busca por data levou até 4,3 ms. Falta conferir
em produção, numa conversa grande de verdade.

## Limites
- Mensagem com data antiga gravada sem aviso em tempo real, com a conversa já aberta, aparece quando a lista é relida.
- O aplicativo, o site e a API pública ainda não pedem a ordem por data e continuam pulando essas mensagens.
- Três casos que já existiam estão na #3359: volta da conexão com mais de 100 mensagens, link da busca com mais de 1000
  depois da procurada, e link para a que chegou ao vivo com a conversa fechada.

## Voltar atrás
Reverter o PR. Não há migration, flag nem dado gravado.
