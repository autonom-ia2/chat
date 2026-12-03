# #3325: a resposta da caixa do WhatsApp API por perfil

- **Entrega:** a resposta da caixa traz os dados do conector apenas para quem administra canais. Regra em `Waha::DadosDoConector`, usada em `_inbox.json.jbuilder` e em `InboxCredentialGuard`.
- **Permissão:** `integration_manage` (o administrador sempre tem). É a chave que já decide quem troca o `webhook_url` e quem reconecta uma caixa.
- **Salvar a caixa:** o que faltar da ligação com o conector continua como está gravado. Trocar essa ligação pede a mesma chave.
- **Tela da caixa:** a do WhatsApp API não envia mais o endereço ao salvar, porque não tem esse campo.
- **Não muda:** `secret` e `hmac_token` (`token_manage`) e a caixa API que não é do WhatsApp API.
- **Validação local:** rubocop, eslint, vitest de `Settings.spec.js`, `guia:check` e `central:check`, sem erro. Os testes de servidor rodam na CI do PR.
- **Migration e flag:** nenhuma.
