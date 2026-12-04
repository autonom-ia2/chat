/* global axios */
import ApiClient from './ApiClient';

// #3363: as conversas que a pessoa fixou no topo da lista dela.
class ConversasFixadasAPI extends ApiClient {
  constructor() {
    super('conversas_fixadas', { accountScoped: true });
  }

  urlDeFixar(conversaId) {
    return `${this.baseUrl()}/conversations/${conversaId}/fixar`;
  }

  fixar(conversaId) {
    return axios.post(this.urlDeFixar(conversaId));
  }

  desafixar(conversaId) {
    return axios.delete(this.urlDeFixar(conversaId));
  }
}

export default new ConversasFixadasAPI();
