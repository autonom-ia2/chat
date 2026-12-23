/* global axios */
import ApiClient from './ApiClient';
import { pollAiRequest } from 'dashboard/helper/aiRequestPolling';

// Cada etapa roda na fila do servidor (#4087); aqui já chega o resultado.
// Prazo: a mais longa é o ensaio, duas respostas de até 30 s.
const PRAZO = { intervalMs: 700, timeoutMs: 90 * 1000 };
const QUEDAS = 5;
const PAUSA_SEM_REDE = 2000;

class PrimeirosPassosAPI extends ApiClient {
  constructor() {
    super('primeiros_passos', { accountScoped: true });
  }

  // etapa: empresa | montar | corrigir | ensaiar. A rede que cai enquanto o
  // servidor trabalha não repete o pedido: só volta a buscar o resultado.
  async pedir(etapa, dados = {}, signal = undefined) {
    const pedido = await axios.post(this.url, { etapa, ...dados }, { signal });
    const buscar = async (quedas = 0) => {
      try {
        return await pollAiRequest(Promise.resolve(pedido), {
          ...PRAZO,
          signal,
        });
      } catch (erro) {
        const semRede = erro.isAxiosError && !erro.response;
        if (!semRede || signal?.aborted || quedas === QUEDAS) throw erro;
        await new Promise(resolve => {
          setTimeout(resolve, PAUSA_SEM_REDE);
        });
        return buscar(quedas + 1);
      }
    };
    const { data } = await buscar();
    return data;
  }

  // "Não é a minha empresa."
  recusar() {
    // A conta é a de agora, mesmo que a pessoa troque de conta no meio.
    const { url } = this;
    return axios.delete(url).catch(() => axios.delete(url));
  }
}

export default new PrimeirosPassosAPI();
