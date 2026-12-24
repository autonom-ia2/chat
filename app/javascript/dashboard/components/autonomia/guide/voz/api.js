/* global axios */
import ApiClient from 'dashboard/api/ApiClient';

// A sessão de voz do Guia (#4086). O áudio não passa por aqui: vai direto do navegador para a OpenAI.
class VozDoGuiaAPI extends ApiClient {
  constructor() {
    super('autonomia/guide/voz', { accountScoped: true });
  }

  // -> { id, sdp, batimento }
  async abrir({ sdp, conversaId }) {
    const { data } = await axios.post(this.url, {
      sdp,
      conversa_id: conversaId,
    });
    return data;
  }

  viva(id, conversaId) {
    return axios.patch(`${this.url}/${id}`, { conversa_id: conversaId });
  }

  encerrar(id) {
    return axios.delete(`${this.url}/${id}`);
  }
}

export default new VozDoGuiaAPI();
