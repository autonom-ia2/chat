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
  // `startOver`, junto dele: religar não bastou; se a caixa continua fora, o login que houver é descartado (#4253).
  // `otherNumber`, `sameNumber` e `cancelOtherNumber`: como em WahaInboxAPI#reconnect (#3419).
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
}

export default new AutonomiaInviteConnectionAPI();
