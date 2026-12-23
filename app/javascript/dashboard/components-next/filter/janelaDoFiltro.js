import { computed } from 'vue';
import { useWindowSize } from '@vueuse/core';
import { espacoDoGuia } from 'dashboard/composables/useEspacoDoGuia';
import { provideDropdownTeleport } from 'dashboard/components-next/dropdown-menu/base/provider';

const TELA_DE_CELULAR = 640;
const LUGAR_PARA_ABRIR_NO_BOTAO = 1100;

// #4084 — a janela do filtro cabe no lugar que sobra: no celular, ou com o Guia na
// tela, ela ocupa a página, rola por dentro e deixa os botões à vista. As listas de
// escolha abrem por fora dela, para não saírem cortadas.
export const useJanelaDoFiltro = () => {
  const { width } = useWindowSize();
  const livre = computed(() => width.value - espacoDoGuia.aoLado);
  const estreita = computed(() => livre.value < TELA_DE_CELULAR);
  const naPagina = computed(
    () =>
      estreita.value ||
      espacoDoGuia.embaixo > 0 ||
      (espacoDoGuia.aoLado > 0 && livre.value < LUGAR_PARA_ABRIR_NO_BOTAO)
  );
  provideDropdownTeleport(naPagina);

  return {
    // O fundo escurecido das outras janelas do celular.
    comFundo: computed(() => estreita.value || espacoDoGuia.embaixo > 0),
    classeDoAdicionar: computed(() => (estreita.value ? '-ms-3 min-h-11' : '')),
    classeDaJanela: computed(() =>
      naPagina.value
        ? 'fixed top-4 end-4 w-[min(750px,calc(100%-2rem))] max-h-[calc(100dvh-2rem-var(--guia-embaixo,0px))] flex flex-col gap-4 p-4'
        : 'w-[min(34rem,calc(100vw-2rem))] lg:w-[750px] grid gap-6 p-6'
    ),
    classeDaLista: computed(() =>
      naPagina.value ? 'min-h-0 -m-1 p-1 overflow-y-auto' : ''
    ),
    classeDoPe: computed(() =>
      estreita.value ? 'flex-col items-start' : 'justify-between'
    ),
    classeDosBotoes: computed(() =>
      estreita.value
        ? 'w-full [&>button]:flex-1 [&>button]:min-h-11'
        : 'flex-shrink-0'
    ),
  };
};
