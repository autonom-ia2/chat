# #2246: ler no celular apaga a bolinha, na caixa do WhatsApp API (etapa 7 do #3325)

- **Entrega deste PR:** só o painel. Com o conector que está no ar hoje, nada muda.
- **Regra:** `Waha::LeituraNoCelular`, um after_action no PATCH da mensagem, no molde do `Waha::RichNative::PlayedReceipt`. Usa o mesmo "visto" do WhatsApp Híbrido (`ConversaCanal::VistaNoCelular`).
- **O que conta:** leitura feita no celular principal (aparelho 0), de mensagem do cliente que o próprio sistema ainda não tinha marcado como lida. WhatsApp Web não conta. Resposta pelo celular e robô também não (#2202).
- **Chave:** `leitura_no_celular` da conta, a mesma do Híbrido.
- **Capacidade:** o motor declara `device_read`, guardada à parte em `Waha::EngineCapabilities.signals` para não aparecer na tela como ação.
- **Para valer numa caixa:** o dono do token do conector gravado nela (`account_token_owner_user_id`), o motor dela em `WAHA_RICH_NATIVE_ENGINES` e ao menos uma conta com `whatsapp_rich_native`, que é o que faz o painel perguntar a capacidade ao motor. Sem o dono, o log mostra `outra_origem`; sem a capacidade, `sem_capacidade`.
- **Log:** `[waha][leitura_no_celular] inbox=<id> motivo=<...> aparelho=<n>`, sem telefone e sem id de mensagem.
- **Não muda:** Híbrido, oficial, status de mensagem enviada, sino e mensagem. Grupo fica de fora.
- **Depende de:** conector com a capacidade, na troca de imagem da etapa 8.
- **Só se prova em aparelho:** que o celular principal chega como aparelho 0, com a confirmação de leitura ligada e desligada, e que só o robô respondendo deixa a bolinha.
- **Validação local:** rubocop, `guia:check`, `central:check`. Os testes de servidor rodam na CI do PR.
- **Migration e chave nova:** nenhuma.
