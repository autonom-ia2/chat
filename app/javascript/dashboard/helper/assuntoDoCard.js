// O assunto do card para mostrar na conversa. O card criado sozinho pela caixa nasce com o nome do contato, o telefone ou
// o código interno do WhatsApp, e o nome do contato pode ser trocado depois (#3330): nada disso é assunto.
// No servidor, a regra é Crm::Subjects::Naming.
const SO_DE_TELEFONE = '0123456789+-() ';
const CODIGOS_DO_WHATSAPP = ['@c.us', '@s.whatsapp.net', '@lid'];

const digitos = texto =>
  [...String(texto || '')].filter(c => c >= '0' && c <= '9').join('');

const ehTelefoneDe = (titulo, telefone) =>
  [...titulo].every(c => SO_DE_TELEFONE.includes(c)) &&
  digitos(titulo) !== '' &&
  digitos(titulo) === digitos(telefone);

const ehCodigoDoWhatsapp = titulo =>
  CODIGOS_DO_WHATSAPP.some(
    fim =>
      titulo.endsWith(fim) &&
      titulo.length > fim.length &&
      [...titulo.slice(0, -fim.length)].every(c => '0123456789:'.includes(c))
  );

export const assuntoDoCard = (tituloDoCard, pessoa) => {
  const titulo = String(tituloDoCard || '').trim();
  const { name, phone_number: telefone } = pessoa || {};
  const semAssunto =
    [name, telefone].includes(titulo) ||
    ehTelefoneDe(titulo, telefone) ||
    ehCodigoDoWhatsapp(titulo);
  return semAssunto ? '' : titulo;
};
