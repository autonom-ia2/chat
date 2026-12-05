/* global axios */
import ApiClient from '../ApiClient';

class AutonomiaInviteConnectionAPI extends ApiClient {
  constructor() {
    super('autonomia/invite_connection', { accountScoped: true });
  }

  show() {
    return axios.get(this.url);
  }

  connection(inboxId) {
    return axios.get(`${this.url}/${inboxId}/connection`);
  }

  // #3407 E13: o código para conectar sem o QR Code.
  requestCode(inboxId) {
    return axios.post(`${this.url}/${inboxId}/request_code`);
  }

  // `onlyIfOut`: a tela não conseguia ver o estado. O servidor não desfaz o login da caixa (#3390).
  reconnect(inboxId, { onlyIfOut = false } = {}) {
    return axios.post(
      `${this.url}/${inboxId}/reconnect`,
      onlyIfOut ? { only_if_out: true } : undefined
    );
  }
}

export default new AutonomiaInviteConnectionAPI();
