import { computed, onBeforeUnmount, ref, watch } from 'vue';
import { useEventListener } from '@vueuse/core';
import { useConexaoPorQr } from 'dashboard/routes/dashboard/settings/inbox/settingsPage/useConexaoPorQr';
import { telaDaConexao } from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/telaDaConexao';

// O código que vence é trocado sozinho, com a pessoa na tela. Depois de tantas
// vezes seguidas sem ninguém ler, espera um toque ou a volta dela.
const RENOVACOES = 5;
const PEDIDOS_DE_CODIGO = 3;
const ENTRE_PEDIDOS = 4000;
const SEM_CONEXAO = ['venceu', 'nao-conectado'];

// O WhatsApp do celular no primeiro acesso (#4087): a conexão é a de sempre
// (useConexaoPorQr); aqui, o que o Guia resolve sem a pessoa pedir.
// `querCodigo`: a tela mostra o código para digitar, e não o QR Code.
export const useAparelho = (props, querCodigo) => {
  const conexao = useConexaoPorQr(props);
  const tela = computed(() => telaDaConexao(conexao));

  let renovacoes = 0;
  const cansou = ref(false);
  // O código que estava na tela venceu, e este já é outro.
  const trocou = ref(false);
  const semCodigo = ref(false);
  // Ela já pediu outro código, e ele também não veio.
  const pediuCodigo = ref(false);
  const insistiu = computed(() => semCodigo.value && pediuCodigo.value);

  const renovar = () => {
    if (!SEM_CONEXAO.includes(tela.value) || document.hidden) return;
    cansou.value = renovacoes >= RENOVACOES;
    if (cansou.value) return;
    renovacoes += 1;
    if (tela.value === 'venceu') trocou.value = true;
    conexao.tapReconnect();
  };
  watch(tela, renovar, { immediate: true });
  useEventListener(document, 'visibilitychange', () => {
    if (document.hidden) return;
    renovacoes = 0;
    renovar();
  });

  const faltaOCodigo = computed(
    () =>
      querCodigo.value &&
      conexao.status.value === 'awaiting_scan' &&
      conexao.canUseCode.value &&
      !conexao.pairingCode.value
  );
  let pedidos = 0;
  let espera = null;
  // Pediu o código de novo: a contagem recomeça, antes de o pedido sair.
  watch(
    querCodigo,
    quer => {
      if (!quer) return;
      pedidos = 0;
      semCodigo.value = false;
    },
    { flush: 'sync' }
  );
  const pedirCodigo = async () => {
    clearTimeout(espera);
    if (!faltaOCodigo.value || conexao.askingCode.value) return;
    pedidos += 1;
    await conexao.requestCode();
    if (!faltaOCodigo.value) {
      pedidos = 0;
      pediuCodigo.value = false;
      return;
    }
    if (pedidos >= PEDIDOS_DE_CODIGO) semCodigo.value = true;
    else espera = setTimeout(pedirCodigo, ENTRE_PEDIDOS);
  };
  const tentarCodigo = () => {
    pedidos = 0;
    semCodigo.value = false;
    pediuCodigo.value = true;
    pedirCodigo();
  };
  watch(faltaOCodigo, falta => falta && pedirCodigo(), { immediate: true });
  onBeforeUnmount(() => clearTimeout(espera));

  // Conectou, e a cena final ainda espera a lista de canais: segue "conectando".
  const terminando = computed(
    () =>
      tela.value === 'conectou' ||
      (conexao.isFinishing.value && !conexao.stalled.value)
  );

  // O caminho comum: o código na tela, ou a caminho.
  const comum = computed(() => {
    if (SEM_CONEXAO.includes(tela.value)) return !cansou.value;
    if (tela.value === 'esperando') return !conexao.stalled.value;
    if (tela.value === 'qr-demorando') return !semCodigo.value;
    return ['qr', 'codigo'].includes(tela.value);
  });

  return {
    conexao,
    tela,
    comum,
    trocou,
    semCodigo,
    insistiu,
    tentarCodigo,
    terminando,
  };
};
