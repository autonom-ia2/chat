/* global axios */
import ApiClient from './ApiClient';

// #4145 — o link da página "Meus seguros": como está o último, mandar e
// cancelar. Só em conta de seguros e para quem pode editar a pessoa.
class MeusSegurosAPI extends ApiClient {
  constructor() {
    super('relacionamentos/pessoas', { accountScoped: true });
  }

  ver(pessoaId, params) {
    return axios.get(`${this.url}/${pessoaId}/meus_seguros`, { params });
  }

  mandar(pessoaId, dados) {
    return axios.post(`${this.url}/${pessoaId}/meus_seguros`, dados);
  }

  cancelar(pessoaId) {
    return axios.delete(`${this.url}/${pessoaId}/meus_seguros`);
  }
}

export default new MeusSegurosAPI();
