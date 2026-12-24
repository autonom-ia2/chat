import VendasNoDirectAPI from 'dashboard/api/vendasNoDirect';
import { soDigitosDoTelefone } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';

// Vender na conversa (#4010): "Chamar no WhatsApp" de quem deixou o número. Abre a conversa no WhatsApp de quem tocou e marca a pessoa como
// chamada; "Ainda não falei" desfaz. A marca que falhou não segura ninguém: a pessoa volta a aparecer na próxima leitura.
export const abrirOWhatsapp = ({ phone }) =>
  window.open(
    `https://wa.me/${soDigitosDoTelefone(phone)}`,
    '_blank',
    'noopener'
  );

export const marcarChamada = async ({ sale_id: id }, chamou) => {
  try {
    const { data } = await VendasNoDirectAPI.marcarChamada(id, chamou);
    return data;
  } catch {
    return null;
  }
};
