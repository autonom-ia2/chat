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

  // `onlyIfOut`: a tela não conseguia ver o estado. O servidor não desfaz o login da caixa (#3390).
  // `startOver`, junto dele: religar não bastou; se a caixa continua fora, o login que houver é descartado (#4253).
  // `otherNumber`: o número da caixa está bloqueado pelo WhatsApp, e quem gerencia vai ler o QR Code com outro (#3419).
  // `cancelOtherNumber`: desistiu do outro número antes de ler; a tela volta a explicar o bloqueio. O login do número bloqueado já foi
  // descartado ao gerar o QR Code: ele não volta sozinho (`number_released`). `sameNumber`: depois de desistir, ler o QR Code com o
  // próprio número bloqueado, quando o bloqueio acabar.
  reconnect(
    inboxId,
    {
      onlyIfOut = false,
      startOver = false,
      otherNumber = false,
      sameNumber = false,
      cancelOtherNumber = false,
    } = {}
  ) {
    const corpo = {
      ...(onlyIfOut && { only_if_out: true }),
      ...(startOver && { start_over: true }),
      ...(otherNumber && { other_number: true }),
      ...(sameNumber && { same_number: true }),
      ...(cancelOtherNumber && { cancel_other_number: true }),
    };
    return axios.post(
      `${this.url}/${inboxId}/reconnect`,
      Object.keys(corpo).length ? corpo : undefined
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
