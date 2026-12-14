/* global axios */
import ApiClient from './ApiClient';

// #3408 — a lupa da conversa: as mensagens desta conversa que têm as palavras, da mais recente para a mais antiga
// (GET /conversations/:id/busca). `antesDe` pede a página seguinte: as mais antigas que a última que veio.
class BuscaNaConversaAPI extends ApiClient {
  constructor() {
    super('conversations', { accountScoped: true });
  }

  buscar(conversaId, { q, antesDe, signal } = {}) {
    return axios.get(`${this.url}/${conversaId}/busca`, {
      params: { q, antes_de: antesDe },
      signal,
    });
  }
}

export default new BuscaNaConversaAPI();
