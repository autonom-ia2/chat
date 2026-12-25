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
// código vai com `onlyIfOut`, que só religa a caixa fora do ar. Se o pedido
// anterior teve tempo e não trouxe código nem conexão, religar não bastou: o
// seguinte começa do zero. `doZero`: a pessoa pediu outro código porque o celular errado leu.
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
      const onlyIfOut = opcoes.onlyIfOut || !(naoBastou || doZero);
      await api.reconnect(id, { ...opcoes, onlyIfOut });
      esperandoDesde = esperandoDesde || Date.now();
      doZero = false;
    },
    comecarDoZero: () => {
      doZero = true;
    },
  };
};
