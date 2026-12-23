import { computed } from 'vue';
import { useWindowSize } from '@vueuse/core';
import wootConstants from 'dashboard/constants/globals';
import { espacoDoGuia } from 'dashboard/composables/useEspacoDoGuia';
import { provideDropdownTeleport } from 'dashboard/components-next/dropdown-menu/base/provider';

// O menu aberto (256 px), a janela (750 px) e o que fica à direita do botão.
const LUGAR_PARA_ABRIR_NO_BOTAO = 1300;

// #4084 — a janela do filtro cabe no lugar que sobra: no celular, ou com o Guia na
// tela, ela ocupa a página, rola por dentro e deixa os botões à vista. As listas de
// escolha abrem por fora dela, para não saírem cortadas. Quem decide é a largura, que
// não muda com o teclado: a barra dos passos some enquanto a pessoa digita.
export const useJanelaDoFiltro = () => {
  const { width } = useWindowSize();
  const livre = computed(() => width.value - espacoDoGuia.aoLado);
  const estreita = computed(
    () => livre.value < wootConstants.SMALL_SCREEN_BREAKPOINT
  );
  const naPagina = computed(
    () =>
      estreita.value ||
      (espacoDoGuia.aoLado > 0 && livre.value < LUGAR_PARA_ABRIR_NO_BOTAO)
  );
  provideDropdownTeleport(naPagina);

  return {
    // O fundo escurecido das outras janelas, na frente da bolinha do Guia.
    comFundo: naPagina,
    classeDoAdicionar: computed(() => [
      naPagina.value && '-ms-3',
      estreita.value && 'min-h-11',
    ]),
    classeDaJanela: computed(() =>
      naPagina.value
        ? [
            'fixed z-[60] top-4 end-4 w-[min(750px,calc(100%-2rem))] max-h-[calc(100dvh-2rem-var(--guia-embaixo,0px))] flex flex-col',
            estreita.value ? 'gap-4 p-4' : 'gap-6 p-6',
          ]
        : 'z-40 w-[min(34rem,calc(100vw-2rem))] lg:w-[750px] grid gap-6 p-6'
    ),
    // No celular, tudo o que se toca tem altura de dedo.
    classeDaLista: computed(() => [
      naPagina.value && 'min-h-0 -m-1 p-1 overflow-y-auto',
      estreita.value &&
        '[&_button]:min-h-11 [&_input]:min-h-11 [&_button:has(.i-lucide-trash)]:min-w-11',
    ]),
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
