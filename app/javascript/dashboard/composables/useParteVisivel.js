import { ref } from 'vue';
import { useEventListener } from '@vueuse/core';

// #4084 — onde começa e termina a parte da página que a pessoa enxerga. Em muitos
// celulares o teclado cobre a página sem diminuir a janela: só a vista encolhe.
export const useParteVisivel = () => {
  const top = ref(0);
  const bottom = ref(Infinity);
  const medir = () => {
    const vista = window.visualViewport;
    top.value = vista?.offsetTop || 0;
    bottom.value = vista ? vista.offsetTop + vista.height : Infinity;
  };
  medir();
  useEventListener(window.visualViewport, ['resize', 'scroll'], medir);
  return { top, bottom };
};
