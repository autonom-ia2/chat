import { sendRegistrationToServer } from 'dashboard/helper/pushHelper';
import { comPrazo } from '../comPrazo';

// Vender na conversa (#4010): o aviso neste celular ou computador. Diz se dá, e pede.
const NO_CELULAR = 'Mobi';
export const noCelular = () =>
  navigator.userAgentData?.mobile ?? navigator.userAgent.includes(NO_CELULAR);

// O iPhone só deixa com o painel instalado na tela de início, e quem já recusou não é perguntado de novo pelo navegador.
export const navegadorPodeAvisar = () =>
  'serviceWorker' in navigator &&
  'PushManager' in window &&
  'Notification' in window &&
  Boolean(window.chatwootConfig?.vapidPublicKey) &&
  Notification.permission !== 'denied';

// true quando este aparelho passou a avisar; false quando a pessoa recusou, fechou a pergunta ou o navegador não deixou.
export const avisarNesteAparelho = async () => {
  if ((await Notification.requestPermission()) !== 'granted') return false;
  try {
    const registro = await comPrazo(navigator.serviceWorker.ready);
    const inscricao = await comPrazo(
      registro.pushManager.subscribe({
        userVisibleOnly: true,
        applicationServerKey: window.chatwootConfig.vapidPublicKey,
      })
    );
    await comPrazo(sendRegistrationToServer(inscricao));
    return true;
  } catch {
    return false;
  }
};
