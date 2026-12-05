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

  // #3407 E13: o código para conectar sem o QR Code.
  requestCode(inboxId) {
    return axios.post(`${this.url}/${inboxId}/request_code`);
  }

  // #3407 frente D: o número está numa caixa de outra conta ou em outro sistema, e o sistema avisa a nossa equipe por e-mail.
  // Na criação ainda não há caixa: vai o número.
  creationHelp({ phone, reason }) {
    return axios.post(`${this.url}/creation_help`, { phone, reason });
  }

  requestHelp(inboxId, reason) {
    return axios.post(`${this.url}/${inboxId}/help`, { reason });
  }

  // `onlyIfOut`: a tela não conseguia ver o estado. O servidor não desfaz o login da caixa (#3390).
  reconnect(inboxId, { onlyIfOut = false } = {}) {
    return axios.post(
      `${this.url}/${inboxId}/reconnect`,
      onlyIfOut ? { only_if_out: true } : undefined
    );
  }

  // #3326: trazer as conversas do período desconectado. O que dá para fazer e como está a última vez.
  trazida(inboxId) {
    return axios.get(`${this.url}/${inboxId}/trazida`);
  }

  trazer(inboxId, pedido) {
    return axios.post(`${this.url}/${inboxId}/trazida`, pedido);
  }

  continuar(inboxId) {
    return axios.post(`${this.url}/${inboxId}/trazida/continuar`);
  }
}

export default new WahaInboxAPI();
