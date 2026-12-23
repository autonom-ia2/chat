import { onBeforeUnmount, ref } from 'vue';
import { useEventListener } from '@vueuse/core';

// A pessoa está escrevendo num campo, com o teclado do celular na tela (#4084).
const ESPERA_MS = 300;
const TECLADO_SUBINDO_MS = 1000;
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

// O teclado aparece como altura que falta, na janela inteira ou só na parte à
// vista, conforme o navegador. O zoom de pinça também encolhe a vista e não conta.
const alturaAVista = () => {
  const vista = window.visualViewport;
  return vista ? vista.height * vista.scale : window.innerHeight;
};

export const useDigitando = () => {
  const digitando = ref(false);
  let espera = null;
  let largura = 0;
  let alturaCheia = 0;

  const tecladoNaTela = () => {
    if (largura !== window.innerWidth) alturaCheia = 0;
    largura = window.innerWidth;
    alturaCheia = Math.max(alturaCheia, alturaAVista(), window.innerHeight);
    return alturaCheia - alturaAVista() > ALTURA_DO_TECLADO;
  };
  tecladoNaTela();

  // Só depois que o teclado acabou de descer: antes disso a tela mudaria de lugar
  // embaixo do dedo de quem saiu do campo tocando em "Criar". Campo que ganhou o
  // foco sozinho, sem abrir teclado, também devolve a barra.
  const conferir = (prazo = ESPERA_MS) => {
    clearTimeout(espera);
    espera = setTimeout(() => {
      if (!tecladoNaTela()) digitando.value = false;
      else if (!abreTeclado(document.activeElement)) conferir();
    }, prazo);
  };

  useEventListener(document, 'focusin', ({ target }) => {
    if (!abreTeclado(target)) return;
    digitando.value = true;
    conferir(TECLADO_SUBINDO_MS);
  });
  useEventListener(document, 'focusout', () => {
    if (digitando.value) conferir();
  });
  const mudouAltura = () => {
    if (!tecladoNaTela()) {
      if (digitando.value) conferir();
    } else if (abreTeclado(document.activeElement)) digitando.value = true;
  };
  useEventListener(window, 'resize', mudouAltura);
  useEventListener(window.visualViewport, 'resize', mudouAltura);
  onBeforeUnmount(() => clearTimeout(espera));

  return digitando;
};
