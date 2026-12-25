/* global axios */
import getUuid from 'widget/helpers/uuid';
import ApiClient from './ApiClient';
import { pollAiRequest } from 'dashboard/helper/aiRequestPolling';

// Cada etapa roda na fila do servidor (#4087); aqui já chega o resultado.
// Prazo: a mais longa é o ensaio, duas respostas de até 30 s.
const PRAZO = { intervalMs: 700, timeoutMs: 90 * 1000 };
const QUEDAS = 30;
const PAUSA_SEM_REDE = 2000;
const INSISTE_NA_CHAVE = 3;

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

  // etapa: empresa | montar | corrigir | conectar | conectou | ensaiar. A `vez` diz ao
  // servidor que é o mesmo pedido quando a rede cai no caminho.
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

  // O "oi" que o agente responde antes de ser ligado. acao: '', 'tentar',
  // 'mandar' ou 'ligar'. Devolve como o teste está.
  async teste(inboxId, metodo = 'get', acao = '', dados = undefined) {
    const { data } = await axios.request({
      method: metodo,
      url: [this.url, 'teste', acao].filter(Boolean).join('/'),
      params: { inbox_id: inboxId },
      data: dados,
    });
    return data;
  }

  // A chave da OpenAI dela; sem nada, a que já está guardada. Devolve certa,
  // errada, sem_credito ou sem_resposta.
  async chave(colada = undefined) {
    const { url } = this;
    const { data } = await insistir(
      () => axios.post(`${url}/chave`, { api_key: colada }),
      undefined,
      QUEDAS - INSISTE_NA_CHAVE
    );
    return data.situacao;
  }

  // O primeiro dia de quem não administra a conta: o que fazer agora.
  async colega() {
    const { data } = await axios.get(`${this.url}/colega`);
    return data;
  }

  // "Não é a minha empresa."
  recusar(signal = undefined) {
    // A conta é a de agora, mesmo que a pessoa troque de conta no meio.
    const { url } = this;
    const avisar = () => axios.delete(url, { signal });
    return insistir(avisar, signal).catch(avisar);
  }
}

export default new PrimeirosPassosAPI();
