/* global axios */
import ApiClient from './ApiClient';

class CallsAPI extends ApiClient {
  constructor() {
    super('calls', { accountScoped: true });
  }

  get(params = {}) {
    return axios.get(this.url, { params });
  }

  // #3890: as ligações em andamento que a pessoa pode ouvir, e o pedido do som de uma delas.
  agora() {
    return axios.get(`${this.url}/agora`);
  }

  escuta(id) {
    return axios.post(`${this.url}/${id}/escuta`);
  }
}

export default new CallsAPI();
