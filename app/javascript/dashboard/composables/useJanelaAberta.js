import {
  computed,
  onBeforeUnmount,
  readonly,
  ref,
  shallowRef,
  watch,
} from 'vue';

// Qual janela está aberta sobre a página (#4084).
//
// A janela nativa (`<dialog>` modal) vive numa camada acima de tudo e trava o que
// está fora dela: para continuar legível e tocável, o Guia entra nela. `temJanela`
// vale também para as outras janelas e gavetas.
// Ficam na frente dele, sem ele dentro, as janelas que o próprio Guia abre (apagar
// uma conversa) e a de novidades, que não tem nada para preencher.
const DA_PAGINA = 'dialog[open]:not([data-do-guia], [data-novidade])';
const OUTRAS = '.modal-mask, [aria-modal="true"], [data-janela-de-filtro]';
export const JANELA_DO_GUIA = Symbol('janela-do-guia');

const janela = shallowRef(null);
// #4168: a janela nativa que a pessoa abriu por último, seja qual for: a ligação entra nela.
const naFrente = shallowRef(null);
const temJanela = ref(false);
const algoNaFrente = computed(() => temJanela.value || Boolean(naFrente.value));
const gavetaAberta = computed(() => temJanela.value && !naFrente.value);
// A janela nativa e a antiga ficam no meio da tela; a gaveta vai até o pé, com os botões no rodapé.
const JANELA_ANTIGA = '.modal-mask:not(.right-aligned)';
const temJanelaAntiga = ref(false);
const noMeio = computed(() => Boolean(naFrente.value) || temJanelaAntiga.value);
let abertas = [];

const aVista = el => el.getClientRects().length > 0;

const ler = () => {
  // Todo `<dialog>` do painel abre com `showModal`.
  const dialogos = document.querySelectorAll(DA_PAGINA);
  janela.value = dialogos[dialogos.length - 1] || null;
  const agora = [...document.querySelectorAll('dialog[open]')];
  const novas = agora.filter(el => !abertas.includes(el));
  // Já estavam abertas antes de alguém olhar: a de cima é a única que o toque alcança.
  const deCima =
    novas.length > 1 &&
    document.elementFromPoint?.(0, 0)?.closest('dialog[open]');
  abertas = [
    ...abertas.filter(el => agora.includes(el)),
    ...novas.filter(el => el !== deCima),
    ...novas.filter(el => el === deCima),
  ];
  naFrente.value = abertas.at(-1) || null;
  temJanela.value =
    dialogos.length > 0 || [...document.querySelectorAll(OUTRAS)].some(aVista);
  temJanelaAntiga.value = [...document.querySelectorAll(JANELA_ANTIGA)].some(
    aVista
  );
};

// Uma leitura por quadro, só enquanto alguém precisa: o Guia na tela ou uma ligação.
let quadro = null;
let observador = null;
let quantos = 0;

const comecar = () => {
  observador = new MutationObserver(() => {
    if (quadro) return;
    quadro = requestAnimationFrame(() => {
      quadro = null;
      ler();
    });
  });
  observador.observe(document.body, {
    subtree: true,
    childList: true,
    attributes: true,
    attributeFilter: ['open', 'aria-modal'],
  });
};

const parar = () => {
  observador?.disconnect();
  observador = null;
  if (quadro) cancelAnimationFrame(quadro);
  quadro = null;
  abertas = [];
  janela.value = null;
  naFrente.value = null;
  temJanela.value = false;
  temJanelaAntiga.value = false;
};

export const useObservarJanelas = ativo => {
  let contado = false;
  const contar = sim => {
    if (sim === contado) return;
    contado = sim;
    quantos += sim ? 1 : -1;
    if (!quantos) {
      parar();
      return;
    }
    if (!sim) return;
    if (!observador) comecar();
    ler();
  };

  watch(ativo, ligado => contar(Boolean(ligado)), { immediate: true });
  onBeforeUnmount(() => contar(false));
};

export const useJanelaAberta = () => ({
  janela,
  naFrente,
  algoNaFrente,
  gavetaAberta,
  noMeio,
  temJanela: readonly(temJanela),
});
