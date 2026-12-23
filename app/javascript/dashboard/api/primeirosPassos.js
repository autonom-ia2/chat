/* global axios */
import ApiClient from './ApiClient';
import { pollAiRequest } from 'dashboard/helper/aiRequestPolling';

// Cada etapa roda na fila do servidor (#4087); aqui já chega o resultado.
// Prazo: a mais longa é o ensaio, duas respostas de até 30 s.
const PRAZO = { intervalMs: 700, timeoutMs: 90 * 1000 };

class PrimeirosPassosAPI extends ApiClient {
  constructor() {
    super('primeiros_passos', { accountScoped: true });
  }

  // etapa: empresa | montar | corrigir | ensaiar
  async pedir(etapa, dados = {}) {
    const { data } = await pollAiRequest(
      axios.post(this.url, { etapa, ...dados }),
      PRAZO
    );
    return data;
  }
}

export default new PrimeirosPassosAPI();
