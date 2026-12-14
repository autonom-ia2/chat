/* global axios */
import ApiClient from './ApiClient';

// #3326 — o membro da caixa reconecta o WhatsApp dela. Mesmas chamadas da tela de quem gerencia (wahaInbox.js).
class WahaMemberConnectionAPI extends ApiClient {
  constructor() {
    super('waha_member_connections', { accountScoped: true });
  }

  connection(inboxId) {
    return axios.get(`${this.url}/${inboxId}/connection`);
  }

  // #3407 E13: o código para conectar sem o QR Code.
  requestCode(inboxId) {
    return axios.post(`${this.url}/${inboxId}/request_code`);
  }

  reconnect(inboxId) {
    return axios.post(`${this.url}/${inboxId}/reconnect`);
  }
}

export default new WahaMemberConnectionAPI();
