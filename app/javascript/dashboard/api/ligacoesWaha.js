/* global axios */
// Ligação de voz da caixa WAHA atendida pelo painel (#3502).
import ApiClient from './ApiClient';

class LigacoesWahaAPI extends ApiClient {
  constructor() {
    super('waha_calls', { accountScoped: true });
  }

  atender(id) {
    return axios.post(`${this.url}/${id}/accept`);
  }

  recusar(id) {
    return axios.post(`${this.url}/${id}/reject`);
  }

  // "Deixar com Bia" (#3530): a agente de IA atende já.
  deixarComAgente(id) {
    return axios.post(`${this.url}/${id}/agente`);
  }

  desligar(id) {
    return axios.post(`${this.url}/${id}/terminate`);
  }

  // Senha nova para voltar ao áudio (internet caiu ou a página recarregou).
  enderecoDoAudio(id) {
    return axios.post(`${this.url}/${id}/audio_token`);
  }

  // #3508: pedir de novo o resumo da ligação gravada.
  resumir(id) {
    return axios.post(`${this.url}/${id}/resumir`);
  }

  ativa() {
    return axios.get(`${this.url}/ativa`);
  }

  chave(inboxId) {
    return axios.get(`${this.url}/chave`, { params: { inbox_id: inboxId } });
  }

  mudarChave(inboxId, ligada) {
    return axios.patch(`${this.url}/chave`, { inbox_id: inboxId, ligada });
  }
}

export default new LigacoesWahaAPI();
