# #3464: resposta com a caixa desconectada aparecia como enviada

- **Achado:** teste da etapa 4 do #3325 (#3349), passo "responder com a caixa fora". Defeito de antes do épico, já anotado como limite no #3373.
- **Causa, lida no conector (`autonom-ia/waha-c2y`, branch `c2y-rich-11`):** depois das tentativas, `ChatWootErrorReporter.ReportError` cria uma nota privada com `in_reply_to` = a mensagem que falhou, com o mesmo `message_type` dela (saída). Não marca a mensagem como falha. O título vem de `whatsapp.message.sending.error`; o erro da API do motor vem depois de `Data: `, em JSON (`ErrorRenderer`).
- **Decisão:** a nota vira atividade escondida (`c2y_hidden`) e a mensagem passa a falha, com o motivo e o "Enviar de novo". Caixa desconectada quando o JSON espera a sessão `WORKING` e encontrou outro estado; senão, texto geral.
- **Cuidado que mudou o desenho:** o conector lê como reenvio todo `message_updated` com `external_error` nulo **ou preenchido** (`chatwoot.webhook.controller.ts`). Marcar a falha do jeito comum faria o conector tentar de novo sozinho. A marca `c2y_falha_no_whatsapp` segura a chave fora do webhook da caixa (`Waha::Conexoes::SoReenvioPedido`) até o "Enviar de novo", que a tira (`Waha::Conexoes::Reenvio`). A marca entrou nas chaves internas do `ContractGuard` (a API não a grava).
- **Também:** na caixa WAHA, o botão "Enviar de novo" não some depois de 24 horas (a janela é da Meta). Notas antigas, já gravadas, viram uma linha curta na tela.
- **Validação local:** rubocop (7 arquivos, sem ofensas); eslint (0 erros); vitest das pastas de mensagem, conversa e prévia com `TZ=UTC` (185 arquivos, 2655 testes, 0 falhas; sem `TZ=UTC`, 1 teste do #1702 que depende do fuso do navegador falha no Mac e passa com `TZ=UTC`); `pnpm i18n:fork:check` ok. Specs de servidor rodam na CI.
- **Revisão:** `/code-review` (5 achados, todos consertados) e `diretor-de-arte` (textos trocados pelos sugeridos).
- **Fora deste PR:** o ✓ falso por ~2 minutos enquanto o conector tenta (falhar na hora quando a caixa já está marcada como desconectada); unificar o formato do motivo com o "Não saiu / O que fazer" da Meta.
- **Migration, env, chave nova:** nenhuma.
