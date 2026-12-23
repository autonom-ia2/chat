/* global axios */
import getUuid from 'widget/helpers/uuid';
import ApiClient from './ApiClient';
import { pollAiRequest } from 'dashboard/helper/aiRequestPolling';

// Cada etapa roda na fila do servidor (#4087); aqui já chega o resultado.
// Prazo: a mais longa é o ensaio, duas respostas de até 30 s.
const PRAZO = { intervalMs: 700, timeoutMs: 90 * 1000 };
const QUEDAS = 30;
const PAUSA_SEM_REDE = 2000;

// Sem rede, ou com o servidor trocando de versão (502 a 504), tenta de novo
// daqui a pouco.
export const foraDoAr = erro =>
  erro.isAxiosError && (!erro.response || erro.response.status > 501);

const insistir = async (fazer, signal, quedas = 0) => {
  try {
    return await fazer();
  } catch (erro) {
    if (!foraDoAr(erro) || signal?.aborted || quedas === QUEDAS) throw erro;
    await new Promise(resolve => {
      setTimeout(resolve, PAUSA_SEM_REDE);
    });
    return insistir(fazer, signal, quedas + 1);
  }
};

class PrimeirosPassosAPI extends ApiClient {
  constructor() {
    super('primeiros_passos', { accountScoped: true });
  }

  // etapa: empresa | montar | corrigir | ensaiar. A `vez` diz ao servidor que é
  // o mesmo pedido quando a rede cai no caminho.
  async pedir(etapa, dados = {}, signal = undefined) {
    const { url } = this;
    const vez = getUuid();
    const pedido = await insistir(
      () => axios.post(url, { etapa, vez, ...dados }, { signal }),
      signal
    );
    const { data } = await insistir(
      () => pollAiRequest(Promise.resolve(pedido), { ...PRAZO, signal }),
      signal
    );
    return data;
  }

  // "Não é a minha empresa."
  recusar() {
    // A conta é a de agora, mesmo que a pessoa troque de conta no meio.
    const { url } = this;
    const avisar = () => axios.delete(url);
    return insistir(avisar).catch(avisar);
  }
}

export default new PrimeirosPassosAPI();
