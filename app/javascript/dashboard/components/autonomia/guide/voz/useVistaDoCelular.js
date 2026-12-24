import { onBeforeUnmount, readonly, ref, watch } from 'vue';
import { useEventListener } from '@vueuse/core';

// No celular, a barra do navegador e o teclado ficam por cima do pé da página, e quem mora lá some (#4086). Com a
// conversa por voz na tela, a plataforma ocupa só o pedaço que a pessoa vê, e a barra fica em cima do teclado.
const teclado = ref(0);
const vistaAlta = ref(Infinity);

export const useVistaDoCelular = ativa => {
  const vista = window.visualViewport;
  let plataforma = null;

  const soltar = () => {
    if (plataforma)
      Object.assign(plataforma.style, { height: '', position: '', top: '' });
    plataforma = null;
    teclado.value = 0;
    vistaAlta.value = Infinity;
  };
  const ajustar = () => {
    if (!vista || !ativa.value) return;
    plataforma = plataforma || document.querySelector('#app[dir]');
    if (!plataforma) return;
    // Com o zoom dos dedos, a vista encolhe e a tela não.
    const altura = Math.round(vista.height * vista.scale);
    plataforma.style.height = `${altura}px`;
    if (vista.scale !== 1) return;
    vistaAlta.value = altura;
    // O iPhone sobe a página para mostrar o campo: a plataforma vai junto.
    plataforma.style.position = 'relative';
    plataforma.style.top = `${Math.round(vista.pageTop)}px`;
    // No Safari, `innerHeight` encolhe quando a página sobe. A altura do documento é a da tela inteira, sempre.
    const tela = document.documentElement.clientHeight;
    teclado.value = Math.max(0, Math.round(tela - vista.offsetTop - altura));
  };

  watch(ativa, sim => (sim ? ajustar() : soltar()), { immediate: true });
  useEventListener(vista, ['resize', 'scroll'], ajustar);
  onBeforeUnmount(soltar);
};

// O que o teclado cobre do pé da tela, em px: a janela nativa e as gavetas se prendem à tela inteira, não à plataforma.
export const alturaDoTeclado = readonly(teclado);
// Quanto da tela a pessoa vê, em px. Fora do celular, não limita nada.
export const alturaDaVista = readonly(vistaAlta);
