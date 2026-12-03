/* global axios */
import ApiClient from './ApiClient';

// Conector WhatsApp API: provisiona a caixa + a conexão do número em uma chamada,
// e expõe a saúde + QR para a tela de Conexão.
class WahaInboxAPI extends ApiClient {
  constructor() {
    super('waha_inboxes', { accountScoped: true });
  }

  create({ phone, name, aiAgent }) {
    return axios.post(this.url, { phone, name, ai_agent: aiAgent });
  }

  connection(inboxId) {
    return axios.get(`${this.url}/${inboxId}/connection`);
  }

  // Só o estado da conexão, sem QR (#1941): para a faixa da lista da caixa.
  status(inboxId) {
    return axios.get(`${this.url}/${inboxId}/status`);
  }

  // `onlyIfOut`: a tela não conseguia ver o estado. O servidor não desfaz o login de uma caixa conectada (#3390).
  reconnect(inboxId, { onlyIfOut = false } = {}) {
    return axios.post(
      `${this.url}/${inboxId}/reconnect`,
      onlyIfOut ? { only_if_out: true } : undefined
    );
  }
}

export default new WahaInboxAPI();
