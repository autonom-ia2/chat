# #3325: a resposta da caixa do WhatsApp API por perfil

- **Entrega:** a resposta da caixa traz os dados do conector apenas para quem administra canais. Regra em `Waha::DadosDoConector`, usada em `_inbox.json.jbuilder` e em `InboxCredentialGuard`.
- **Permissão:** `integration_manage` (o administrador sempre tem). É a chave que já decide quem troca o `webhook_url` e quem reconecta uma caixa.
- **Ligação com o conector:** só o servidor grava (criação da caixa pela tela, convite e a tarefa que atualiza caixas antigas). A API de caixas não a cria nem a troca, para nenhum perfil, e responde 422.
- **Salvar a caixa:** sem esses dados, ou com os mesmos valores, continua salvando. A ligação, a marca do convite e a configuração de campanha que não vierem no envio ficam como estão gravadas.
- **Tela da caixa:** a do WhatsApp API não envia mais o endereço ao salvar, porque não tem esse campo.
- **Não muda:** `secret` e `hmac_token` (`token_manage`) e a caixa API que não é do WhatsApp API.
- **Validação local:** rubocop, eslint, vitest de `Settings.spec.js`, `guia:check` e `central:check`, sem erro. Os testes de servidor rodam na CI do PR.
- **Migration e flag:** nenhuma.
