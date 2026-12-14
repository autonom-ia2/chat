// Estado da conexão do WhatsApp de uma caixa WAHA comum, para a faixa da lista
// (#1941, item 5). Consulta ao abrir e a cada 60 s enquanto a lista está montada;
// troca de caixa ou saída da lista param a consulta. Sem resposta, sem faixa.
// Com a aba escondida, não consulta: a vez que passou é consultada quando a pessoa volta (#3388).
import { computed, onBeforeUnmount, ref, toValue, watch } from 'vue';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import { INBOX_TYPES } from 'dashboard/helper/inbox';

export const INTERVALO_DA_CONSULTA = 60 * 1000;

// Só estes pedem ação de quem atende. "connecting" e "unknown" passam sozinhos.
// #3419: `banned` (o WhatsApp bloqueou o número) e `engine_issue` (problema do nosso lado) têm faixa própria.
// #3451: `preparing` (a caixa espera o IP próprio do número) também: pode levar horas, e sem faixa a caixa parece pronta.
export const ESTADOS_COM_FAIXA = [
  'awaiting_scan',
  'failed',
  'disconnected',
  'banned',
  'engine_issue',
  'preparing',
];

// Sem acesso à caixa (ou caixa que não é do conector): a resposta não muda
// consultando de novo, então a consulta para.
const RECUSAS_DEFINITIVAS = [401, 403, 404, 422];

const idDaCaixaDoWaha = caixa =>
  caixa?.id && caixa.channel_type === INBOX_TYPES.API && caixa.waha_provider
    ? caixa.id
    : null;

export const useEstadoDaConexao = caixa => {
  const estado = ref(null);
  // Como esta pessoa reconecta a caixa (gestor, convite, membro) ou, sem caminho, a quem pedir (#3326).
  const caminho = ref(null);
  const nomes = ref([]);
  // #3419: fim do bloqueio do WhatsApp, em segundos (null: sem prazo).
  const bloqueadoAte = ref(null);
  let relogio = null;
  // Cada consulta leva o número da rodada: resposta de caixa antiga não pinta a faixa da nova.
  let rodada = 0;
  // A vez que chegou com a aba escondida.
  let atrasada = null;

  const parar = () => {
    clearInterval(relogio);
    relogio = null;
    atrasada = null;
    rodada += 1;
    estado.value = null;
  };

  const consultar = async (id, daRodada) => {
    try {
      const { data } = await WahaInboxAPI.status(id);
      if (daRodada !== rodada) return;
      estado.value = data?.status ?? null;
      caminho.value = data?.reconnect_via ?? null;
      nomes.value = data?.ask_names ?? [];
      bloqueadoAte.value = data?.banned_until ?? null;
    } catch (erro) {
      if (daRodada !== rodada) return;
      // Erro de rede ou do servidor: sem faixa até a próxima consulta.
      estado.value = null;
      if (RECUSAS_DEFINITIVAS.includes(erro?.response?.status)) parar();
    }
  };

  watch(
    () => idDaCaixaDoWaha(toValue(caixa)),
    id => {
      parar();
      if (!id) return;
      const daRodada = rodada;
      const vez = () => {
        atrasada = document.hidden ? vez : null;
        if (!atrasada) consultar(id, daRodada);
      };
      vez();
      relogio = setInterval(vez, INTERVALO_DA_CONSULTA);
    },
    { immediate: true }
  );

  const aoMudarDeAba = () => atrasada?.();
  document.addEventListener('visibilitychange', aoMudarDeAba);

  onBeforeUnmount(() => {
    document.removeEventListener('visibilitychange', aoMudarDeAba);
    parar();
  });

  return {
    caminho,
    nomes,
    estado,
    bloqueadoAte,
    mostrar: computed(() => ESTADOS_COM_FAIXA.includes(estado.value)),
  };
};
