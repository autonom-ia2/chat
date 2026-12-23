import { onBeforeUnmount, ref } from 'vue';
import { useEventListener } from '@vueuse/core';

// A pessoa está escrevendo num campo, com o teclado do celular na tela (#4084).
const ESPERA_MS = 300;
const ALTURA_DO_TECLADO = 120;
const DE_TEXTO = [
  'text',
  'search',
  'email',
  'url',
  'tel',
  'password',
  'number',
];

const abreTeclado = el => {
  if (!el || el.readOnly || el.disabled) return false;
  if (el.isContentEditable || el.tagName === 'TEXTAREA') return true;
  return el.tagName === 'INPUT' && DE_TEXTO.includes(el.type);
};

const tecladoNaTela = () => {
  const vista = window.visualViewport;
  return (
    Boolean(vista) && window.innerHeight - vista.height > ALTURA_DO_TECLADO
  );
};

export const useDigitando = () => {
  const digitando = ref(false);
  let espera = null;

  // Só depois que o teclado acabou de descer: antes disso a tela mudaria de lugar
  // embaixo do dedo de quem saiu do campo tocando em "Criar".
  const conferir = () => {
    clearTimeout(espera);
    espera = setTimeout(() => {
      if (abreTeclado(document.activeElement)) return;
      if (tecladoNaTela()) conferir();
      else digitando.value = false;
    }, ESPERA_MS);
  };

  useEventListener(document, 'focusin', ({ target }) => {
    if (abreTeclado(target)) digitando.value = true;
  });
  useEventListener(document, 'focusout', () => {
    if (digitando.value) conferir();
  });
  onBeforeUnmount(() => clearTimeout(espera));

  return digitando;
};
