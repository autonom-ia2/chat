# #3794 — NO do servidor no LOGIN/AUTHENTICATE. Continua sendo um Net::IMAP::NoResponseError para quem já o tratava;
# o Inboxes::FetchImapEmailsJob usa a classe para saber que a recusa veio da autenticação, e não de outro comando.
class Imap::LoginRecusado < Net::IMAP::NoResponseError; end
