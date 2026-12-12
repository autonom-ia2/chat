// #3719 PR 3c (decisão 10) — o "Fale com a gente" da Cotação: o WhatsApp de vendas da Hub2You
// (`HUB2YOU_WHATSAPP_VENDAS`, só os dígitos, com o DDI) com a mensagem pronta. Sem o número, o e-mail da equipe
// (`WHATSAPP_CONNECTION_HELP_EMAIL`), também com a mensagem pronta. Sem nenhum dos dois: null, e quem chama não mostra
// o botão (o texto ao lado continua dizendo o que fazer).
export const faleComAGente = (globalConfig, { mensagem, assunto }) => {
  const digitos = [...(globalConfig?.hub2youWhatsappVendas || '')]
    .filter(c => c >= '0' && c <= '9')
    .join('');
  if (digitos) {
    return {
      tipo: 'whatsapp',
      endereco: `https://wa.me/${digitos}?text=${encodeURIComponent(mensagem)}`,
    };
  }
  const email = globalConfig?.whatsappConnectionHelpEmail?.trim();
  if (email) {
    return {
      tipo: 'email',
      endereco: `mailto:${email}?subject=${encodeURIComponent(assunto)}&body=${encodeURIComponent(mensagem)}`,
    };
  }
  return null;
};
