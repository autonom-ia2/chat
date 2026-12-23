import { onBeforeUnmount, readonly, ref, shallowRef, watch } from 'vue';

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
const temJanela = ref(false);

const aVista = el => el.getClientRects().length > 0;

const ler = () => {
  // Todo `<dialog>` do painel abre com `showModal`.
  const dialogos = document.querySelectorAll(DA_PAGINA);
  janela.value = dialogos[dialogos.length - 1] || null;
  temJanela.value =
    dialogos.length > 0 || [...document.querySelectorAll(OUTRAS)].some(aVista);
};

// Uma leitura por quadro, só enquanto o Guia está na tela (`ativo`).
export const useObservarJanelas = ativo => {
  let quadro = null;
  const observador = new MutationObserver(() => {
    if (quadro) return;
    quadro = requestAnimationFrame(() => {
      quadro = null;
      ler();
    });
  });

  const parar = () => {
    observador.disconnect();
    if (quadro) cancelAnimationFrame(quadro);
    quadro = null;
    janela.value = null;
    temJanela.value = false;
  };

  watch(
    ativo,
    ligado => {
      parar();
      if (!ligado) return;
      ler();
      observador.observe(document.body, {
        subtree: true,
        childList: true,
        attributes: true,
        attributeFilter: ['open', 'aria-modal'],
      });
    },
    { immediate: true }
  );
  onBeforeUnmount(parar);
};

export const useJanelaAberta = () => ({
  janela,
  temJanela: readonly(temJanela),
});
