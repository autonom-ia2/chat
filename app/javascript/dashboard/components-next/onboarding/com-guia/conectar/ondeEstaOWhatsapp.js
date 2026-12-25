import { INBOX_TYPES, ehWhatsappDoCelular } from 'dashboard/helper/inbox';
import {
  ESTADOS,
  estadoDoCanal,
} from 'dashboard/routes/dashboard/settings/inbox/canais/estadoDoCanal';
import { ehDoOficial } from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/jornada';

// O cadastro do número que a Meta ainda pede, e que dá para terminar aqui.
export const faltaOCadastro = canal =>
  canal?.channel_type === INBOX_TYPES.WHATSAPP &&
  Boolean(canal.reauthorization_required) &&
  canal.provider_config?.source === 'embedded_signup';

// Em que passo a pessoa está, pelos canais que a conta já tem: { passo, canal }.
// null: ainda não começou a conectar. `emTeste`: a caixa do teste que ela deixou
// no meio, que vale mais que outro WhatsApp conectado.
export const ondeEstaOWhatsapp = (canais, emTeste = null) => {
  const whatsapps = canais.filter(
    canal => ehWhatsappDoCelular(canal) || ehDoOficial(canal)
  );
  const conectados = whatsapps.filter(
    canal => estadoDoCanal(canal) === ESTADOS.FUNCIONANDO
  );
  const conectado =
    conectados.find(canal => canal.id === emTeste) || conectados[0];
  if (conectado) return { passo: 'conectou', canal: conectado };
  // O mais novo: quem trocou o número e saiu volta para o certo.
  const doCelular = whatsapps
    .filter(ehWhatsappDoCelular)
    .sort((a, b) => b.id - a.id)[0];
  if (doCelular) return { passo: 'aparelho', canal: doCelular };
  const oficial = whatsapps.find(faltaOCadastro);
  return oficial ? { passo: 'oficial', canal: oficial } : null;
};
