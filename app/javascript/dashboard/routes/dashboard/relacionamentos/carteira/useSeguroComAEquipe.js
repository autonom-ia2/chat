// #4148 — o estado da faixa do seguro numa conversa: lê do servidor, manda o
// toque e relê sozinho enquanto o agente está a caminho. Quando outra pessoa já
// andou com a pergunta (`mudou`), a tela só mostra como ficou.
import { computed, onScopeDispose, ref } from 'vue';
import SeguroComAEquipeAPI from 'dashboard/api/seguroComAEquipe';

export const RELER_EM_MS = 3000;
export const TENTAR_EM_MS = 15000;
// "Esperando" o cliente não anda sozinho, a não ser enquanto o "Desfazer" vale.
const emAndamento = novo =>
  ['lendo', 'pronto'].includes(novo?.estado) ||
  (novo?.estado === 'esperando' && novo.podeDesfazer);

export const useSeguroComAEquipe = conversaId => {
  const dados = ref(null);
  const ocupado = ref(false);
  let relogio = null;
  let pedido = 0;

  const receber = novo => {
    dados.value = novo ?? null;
    clearTimeout(relogio);
    if (emAndamento(novo))
      // eslint-disable-next-line no-use-before-define
      relogio = setTimeout(carregar, RELER_EM_MS);
  };

  // A leitura que falha não vira aviso: a faixa fica como está. Se ainda não
  // havia faixa e o servidor não respondeu, tenta de novo daqui a pouco.
  const carregar = async () => {
    if (ocupado.value) return;
    pedido += 1;
    const meu = pedido;
    try {
      const { data } = await SeguroComAEquipeAPI.ler(conversaId);
      if (meu === pedido) receber(data.seguroComAEquipe);
    } catch (erro) {
      if (meu !== pedido) return;
      receber(dados.value);
      const respondeu = erro?.response?.status < 500;
      if (!dados.value && !respondeu)
        relogio = setTimeout(carregar, TENTAR_EM_MS);
    }
  };

  // `corpo.evento`: o passo de quando a pessoa começou, se a faixa já releu.
  // -> o código da recusa, '' quando a conexão caiu, ou null quando deu certo.
  const agir = async (acao, corpo = {}) => {
    if (ocupado.value || !(dados.value || corpo.evento)) return null;
    ocupado.value = true;
    pedido += 1;
    let recusa = null;
    try {
      const { data } = await SeguroComAEquipeAPI.agir(conversaId, {
        acao,
        evento: dados.value?.evento,
        ...corpo,
      });
      receber(data.seguroComAEquipe);
    } catch (erro) {
      recusa = erro?.response?.data?.error ?? '';
      // O relógio pode ter batido no meio do toque, e não se armou de novo.
      receber(dados.value);
    } finally {
      ocupado.value = false;
    }
    if (recusa !== 'mudou') return recusa;
    await carregar();
    return null;
  };

  onScopeDispose(() => {
    pedido += 1;
    clearTimeout(relogio);
  });

  return {
    dados: computed(() => dados.value),
    ocupado: computed(() => ocupado.value),
    carregar,
    agir,
    clientes: async termo =>
      (await SeguroComAEquipeAPI.clientes(conversaId, termo)).data,
    arquivos: async () =>
      (await SeguroComAEquipeAPI.arquivos(conversaId)).data.arquivos,
  };
};
