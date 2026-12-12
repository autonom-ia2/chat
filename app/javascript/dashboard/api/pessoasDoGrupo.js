/* global axios */
// #3329 — as pessoas de um grupo do WhatsApp, para marcar com @ (Api::V1::Accounts::Conversations::PessoasDoGrupoController).
//   GET /conversations/:id/pessoas_do_grupo → { payload: [{ id, name, phone_number, salvo_como?, nome_no_grupo? }], complete }
import ApiClient from './ApiClient';

// Passou disso, a lista sai da frente: a mensagem nunca espera por ela.
export const PRAZO_DA_LISTA_MS = 8000;

class PessoasDoGrupoAPI extends ApiClient {
  constructor() {
    super('conversations', { accountScoped: true });
  }

  daConversa(conversaId) {
    return axios.get(`${this.url}/${conversaId}/pessoas_do_grupo`, {
      timeout: PRAZO_DA_LISTA_MS,
    });
  }
}

export default new PessoasDoGrupoAPI();
