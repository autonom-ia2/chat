# #3637 item 3: a ligação do WhatsApp conta nas campanhas (10/12/2026)

Part of #3475. Regras decididas pelo Rodrigo em 10/12/2026 (corpo da Issue #3637, seção "Regras das campanhas").

## Antes
- A ligação na caixa WAHA entra como uma linha de atividade (`waha_call_summary`), e "respondeu" só olhava mensagem
  `incoming`: quem ligou de volta contava como "não respondeu" e recebia a segunda mensagem.
- A ligação feita pela equipe não atualizava `contacts.last_activity_at` (a linha não tem o cliente como autor).
- No WhatsApp Oficial, a ligação recebida (`voice_call`) já era `incoming` e ia ao opt-out com o texto "ligação", sem
  conteúdo para o modelo avaliar.

## Decisões
1. **Quem ligou de volta respondeu.** `CampaignJourney::LigacaoRecebida` diz o que é a linha de uma ligação recebida
   (atendida, ou perdida com o painel acompanhando; a feita pela equipe, `direcao: 'saida'`, e a mensagem escondida do desfecho ficam de fora). Ela
   passa a valer no `ReplyMarkListener`/`ReplyMarker` (marca da campanha, que alimenta respostas, compras e duas versões)
   e no reenvio (`Reenvio::QuemRecebe#escreveram_depois`, mesma regra em SQL).
2. **Opt-out da primeira resposta só com resumo.** O `Waha::Ligacoes::ResumoJob`, com o resumo pronto, chama
   `CampaignJourney::OptOutReply.ligacao_resumida`; o modelo recebe o resumo no formato da `LinhaDoTempo` (#3627). Sem
   resumo, a ligação não vai ao modelo e não toma a vez do texto como primeira resposta. A ligação do WhatsApp Oficial
   (`voice_call`), que não tem resumo, deixa de ir ao modelo. O resumo pronto mas vazio também não vai e não toma a
   vez. Só o ResumoJob põe a ligação no opt-out (o ReplyMarkJob não), para uma fila atrasada não avaliar a mesma
   ligação duas vezes; o resumo vai inteiro ao modelo (até 1.500 caracteres, contra 1.000 da mensagem escrita).
3. **Ligação feita conta como última interação só se o cliente atendeu.** `Concerns::CallInteracaoDoContato` (no `Call`)
   carimba `last_activity_at` quando a ligação feita ganha o início, ou conclui com duração sem o aviso do início. O
   início é gravado quando o cliente atende na WAHA (`Waha::Ligacoes::Saida`) e no WhatsApp Oficial
   (`Whatsapp::IncomingCallService`); a ligação feita pelo Twilio usa o mesmo início, sem conferência própria neste PR.
   A recebida segue pela linha dela, como antes.
4. Janela de 24 h do WhatsApp Oficial e melhor horário: sem mudança.

## Fora deste PR
- Caixa WAHA sem as mensagens ricas: a ligação já chega como mensagem `incoming` de texto e segue como antes (inclusive
  no opt-out).
- Falha ao pôr o opt-out na fila logo depois do resumo pronto (Redis fora): a nova tentativa do ResumoJob vê o resumo
  pronto e não repete o aviso, e aquela ligação fica sem avaliação de opt-out. O cliente ainda pode pedir por escrito.
- Automação (`conversa.cliente_respondeu`, `Autonomia::Automacao::Escuta`) ainda não vê a ligação: é dos itens 1 e 2.

## Revisão da junção do lote 2 (#3648)
A revisão do lote achou três pontos, os três reais, consertados sobre a cabeça do lote (`Call::Eventos` só existe lá):
1. **Perdida sem ninguém saber.** Na caixa sem `ligacoes_no_painel` (e na ligação de vídeo) não há registro `Call`, nem
   evento "perdida", nem aviso: a ligação perdida tirava o cliente do reenvio sem ninguém ficar sabendo. Agora a perdida só
   conta com o registro da ligação (`LigacaoRecebida.conta?`/`.respostas`); a atendida conta sempre. Como a linha nasce
   tocando, antes do registro, a marca sai também pelo evento `ligacao.recebida` (`Call::Eventos`) e pela linha que vira
   atendida (`message_updated`). Sem painel e sem atender, o cliente segue no reenvio, como antes.
2. **Resumo refeito dias depois.** `OptOutReply.ligacao_resumida` usa a janela dos eventos da ligação
   (`Call#acabou_ha_pouco?`, `JANELA_DO_RESUMO`, agora público): a ligação velha não vai ao modelo.
3. **Texto antes do resumo.** A vez de ir ao modelo é uma por mensagem da campanha: a primeira resposta que chega à
   avaliação fica com ela, de forma atômica (Redis SET NX, `OptOutReply#tomar_a_vez!`), e as outras não vão ao modelo.
   Uma primeira versão olhava, para a ligação, o que veio depois dela; o Codex mostrou que o texto e a ligação se
   bloqueavam um ao outro quando o resumo ficava pronto antes do job do texto rodar, e nenhum ia ao opt-out.
   Na rodada seguinte, o Codex e a revisão do lote acharam o mesmo ponto: o texto que tomava a vez e falhava no provedor
   segurava a vez, e a ligação anterior, resumida antes da nova tentativa, ficava sem avaliação. Agora a resposta mais
   antiga toma a vez de uma mais nova ainda não avaliada (troca atômica, WATCH/MULTI); a vez avaliada (`<id>:avaliada`)
   não se toma. Fica aceito: se as duas avaliações correm ao mesmo tempo (a mais nova já no modelo quando a mais antiga
   toma a vez), as duas vão ao modelo uma vez cada. A terceira rodada do Codex mostrou que o EXEC abortado (outra resposta gravou
   a vez entre a leitura e a gravação) encerrava o job sem decidir: agora lê de novo e decide (até 3 vezes).

## Validação
- rubocop 1.75.6 (mesmas versões do Gemfile.lock) nos arquivos alterados: sem ofensas.
- `node scripts/guide-map/check.mjs`: mapa do Guia em dia.
- rspec: só na CI (regra do projeto).
