import InviteConnectionAPI from 'dashboard/api/autonomia/inviteConnection';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import WahaMemberConnectionAPI from 'dashboard/api/wahaMemberConnection';

// O caminho de cada pessoa, que o servidor diz em `via` (Waha::Conexoes::QuemReconecta).
const CAMINHOS = {
  gestor: WahaInboxAPI,
  convite: InviteConnectionAPI,
  membro: WahaMemberConnectionAPI,
};

const TEMPO_DE_RELIGAR = 15000;

// #4253 — a conexão pelo Guia nunca derruba quem está conectado: todo pedido de
// código vai com `onlyIfOut`, e o servidor não mexe na caixa que está de pé. Se o
// pedido anterior teve tempo e não trouxe código nem conexão, religar não bastou: o
// seguinte também começa do zero, se ela ainda estiver fora. `doZero`: a pessoa pediu
// outro código porque o celular errado leu, e aí a conexão dele sai.
export const conexaoCuidadosa = via => {
  const api = CAMINHOS[via];
  let esperandoDesde = 0;
  let doZero = false;
  return {
    connection: async id => {
      const resposta = await api.connection(id);
      if (resposta.data.qr || resposta.data.connected) esperandoDesde = 0;
      return resposta;
    },
    requestCode: id => api.requestCode(id),
    reconnect: async (id, opcoes = {}) => {
      const naoBastou =
        esperandoDesde > 0 && Date.now() - esperandoDesde >= TEMPO_DE_RELIGAR;
      const onlyIfOut = opcoes.onlyIfOut || !doZero;
      const startOver = naoBastou && !opcoes.onlyIfOut && onlyIfOut;
      await api.reconnect(id, {
        ...opcoes,
        onlyIfOut,
        ...(startOver && { startOver }),
      });
      esperandoDesde = esperandoDesde || Date.now();
      doZero = false;
    },
    comecarDoZero: () => {
      doZero = true;
    },
  };
};
