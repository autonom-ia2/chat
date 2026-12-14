# Nome e foto acompanham o perfil do WhatsApp (#3677)

Sem migration e sem flag. Decisão do Rodrigo (11/12): troca automática, sem aviso nem pergunta; nome escrito por pessoa no
painel continua protegido.

## Decisões

- **Origem do nome, por comparação.** `contacts.additional_attributes['nome_no_whatsapp']` guarda o último nome de perfil
  que o WhatsApp mostrou. O nome atual veio do WhatsApp quando é automático (`Waha::NomeAutomatico`) ou igual a esse
  registro; qualquer outro foi escrito por uma pessoa (painel, importação, API) e nunca é trocado. Não há marca a gravar
  em cada tela que edita nome: editar já separa o nome do registro.
- **Contato de antes da regra (sem registro).** Na primeira vez que o perfil aparece, nome igual ao perfil conta como do
  WhatsApp e passa a acompanhar. Nome diferente: não há como saber quem escreveu, o nome fica e o perfil é registrado. Os
  contatos que já estão desatualizados ficam para uma varredura à parte, com OK.
- **Fora do nome automático, só o nome do perfil conta.** A agenda do celular é escrita pela empresa (e pelo próprio
  chat2you, `Waha::AgendaDoContato`) e não muda quando o número troca de dono.
- **Caixa WAHA.** A busca do nome no motor (`Waha::NomeDoContato`) também roda para o nome que acompanha o perfil: só na
  mensagem do cliente, 1 por dia por contato (a mesma chave do Redis; o nome automático segue com 1 por hora).
- **Oficial e híbrida.** O nome do perfil vem em cada mensagem da Cloud, sem consulta extra: a mesma regra no
  `Whatsapp::IncomingMessageBaseService#update_contact_with_profile_name`. A chamada recebida (enterprise) só cria contato
  e não foi mexida: a próxima mensagem acerta o nome.
- **Foto.** Troca quando o WhatsApp mostra uma diferente, também para quem já tem foto. "Igual" compara o endereço sem os
  parâmetros de validade (`foto_no_whatsapp`), gravado só depois que o `Whatsapp::FotoDoPerfilJob` anexou a foto: download
  que falhou é tentado de novo na próxima busca. Sem foto no WhatsApp (tirada ou escondida), sai só a foto que essa busca
  anexou (`foto_no_whatsapp_anexo` = id do anexo); foto subida por pessoa, ou de antes da regra, fica.
- **"Sem foto" na caixa WAHA só vale com resposta confiável:** perguntado pelo endereço que o WhatsApp informou ao conector
  (`waha_whatsapp_jid`, que acerta o nono dígito) e com a sessão `WORKING`. Pelo telefone gravado ou com a sessão parada, a
  foto fica.
- **Foto na caixa WAHA.** Antes, só na criação do contato. Agora a mesma busca da híbrida, perguntando pelo endereço que o
  WhatsApp informou ao conector (`Waha::FotoDoContato`, subclasse
  de `WhatsappHybrid::FotoDoContato`) com os mesmos limites: 1 consulta por contato a cada 7 dias, por sessão 1 a cada 15 s
  e 300 por dia, pausa de 1 hora em erro do motor. Sem flag.
- **Nome automático conferido de novo com o contato travado** (a Cloud passa um bloco, não o valor de antes da trava).
- **Registros direto na coluna**, com merge no banco: não disparam o "contato atualizado" (webhook, tela) a cada mensagem.

## Validação

- rubocop dos arquivos tocados (M4, config do repositório): sem ofensas.
- rspec só na CI: `spec/services/whatsapp/perfil_do_contato_spec.rb`, `spec/services/waha/nome_do_contato_spec.rb`,
  `spec/services/waha/foto_do_contato_spec.rb`, `spec/services/whatsapp_hybrid/foto_do_contato_spec.rb`,
  `spec/jobs/whatsapp/foto_do_perfil_job_spec.rb`,
  `spec/services/whatsapp/incoming_message_service_spec.rb`.
