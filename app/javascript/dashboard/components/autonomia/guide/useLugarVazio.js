import { computed, ref, toValue, watch } from 'vue';
import {
  useDebounceFn,
  useEventListener,
  useFocusWithin,
  useMutationObserver,
  useThrottleFn,
  useTimeoutFn,
} from '@vueuse/core';

// #4178 — o balão de apresentação do Guia só aparece sobre o fundo liso da tela: em cima
// de um passo ou de um botão, quem está começando não acha o que tocar.
const TELA_PARADA = 800; // ms sem a tela mudar, para aparecer
const SAIDA = 150; // ms, no máximo, para sair da frente do que chegou
const SOLTOU = 300; // ms depois de o dedo sair: o clique do toque chega antes disso
const FOLGA = 16; // px livres em volta do balão
const MALHA = 10; // px entre um ponto olhado e outro: menor que uma linha de texto

const NUNCA_COBRIR =
  'input, textarea, img, svg, canvas, video, iframe, [contenteditable="true"]';

const cruza = (a, b) =>
  a.left < b.right && a.right > b.left && a.top < b.bottom && a.bottom > b.top;

const contem = (a, b) =>
  a.left <= b.left &&
  a.right >= b.right &&
  a.top <= b.top &&
  a.bottom >= b.bottom;

const temTextoNaArea = (elemento, area) =>
  [...elemento.childNodes].some(no => {
    if (no.nodeType !== Node.TEXT_NODE || !no.textContent.trim()) return false;
    const linhas = document.createRange();
    linhas.selectNodeContents(no);
    return [...linhas.getClientRects()].some(linha => cruza(linha, area));
  });

const TRANSPARENTE = 'rgba(0, 0, 0, 0)';
const temMoldura = estilo =>
  estilo.backgroundColor !== TRANSPARENTE ||
  estilo.boxShadow !== 'none' ||
  estilo.outlineStyle !== 'none' ||
  ['Top', 'Right', 'Bottom', 'Left'].some(
    lado => parseFloat(estilo[`border${lado}Width`]) > 0
  );

// Texto, botão, campo, imagem; o que flutua (janela, gaveta, ligação); e a borda de
// cartão ou linha. A moldura que tem o balão inteiro dentro é o fundo dele.
const ocupa = (elemento, area) => {
  const estilo = getComputedStyle(elemento);
  return (
    elemento.matches(NUNCA_COBRIR) ||
    estilo.cursor === 'pointer' ||
    estilo.position === 'fixed' ||
    temTextoNaArea(elemento, area) ||
    (temMoldura(estilo) && !contem(elemento.getBoundingClientRect(), area))
  );
};

const carregando = () =>
  [...document.querySelectorAll('[data-pagina] .animate-spin')].some(
    roda => roda.getClientRects().length > 0
  );

// O balão com a folga em volta. Do lado da barra lateral ele encosta de propósito: ali a
// área termina onde a barra termina.
const areaDoBalao = (balao, barra) => {
  const { left, right, top, bottom } = balao.getBoundingClientRect();
  const borda = barra.getBoundingClientRect();
  const barraAntes = borda.left <= left;
  return {
    left: barraAntes ? Math.max(left - FOLGA, borda.right) : left - FOLGA,
    right: barraAntes ? right + FOLGA : Math.min(right + FOLGA, borda.left),
    top: top - FOLGA,
    bottom: bottom + FOLGA,
  };
};

const lugarVazio = (balao, barra) => {
  const area = areaDoBalao(balao, barra);
  if (area.top < 0 || area.left < 0 || area.right > window.innerWidth) {
    return false;
  }

  const embaixo = new Set();
  for (let x = area.left + 1; x < area.right; x += MALHA) {
    for (let y = area.top + 1; y < area.bottom; y += MALHA) {
      document.elementsFromPoint(x, y).forEach(e => embaixo.add(e));
    }
  }
  // Da barra lateral só entra aqui o que sai dela, como o menu da foto aberto.
  return [...embaixo].every(
    elemento => balao.contains(elemento) || !ocupa(elemento, area)
  );
};

// `ativo`: há um balão para mostrar. `pagina`: o endereço aberto. O balão espera a tela
// parar de mudar. Se algo chega embaixo dele, sai e só volta em outra página; com o dedo
// ou o foco nele, espera a pessoa sair, para o toque não cair no que chegou.
export function useLugarVazio(balao, { ativo, pagina, barraLateral }) {
  const vazio = ref(false);
  let jaSaiu = false;
  const comPonteiro = ref(false);
  const { focused: comFoco } = useFocusWithin(balao);

  const cabe = () => lugarVazio(balao.value, barraLateral());

  const aparecer = useDebounceFn(() => {
    if (!balao.value || jaSaiu) return;
    vazio.value = !carregando() && cabe();
  }, TELA_PARADA);
  const sair = () => {
    if (!vazio.value || comPonteiro.value || comFoco.value || cabe()) return;
    vazio.value = false;
    jaSaiu = true;
  };
  const sairLogo = useThrottleFn(sair, SAIDA, true);
  // O que se mexe só na barra lateral não adia o balão, mas pode abrir em cima do lugar dele.
  const mudou = (soNaBarra = false) => {
    if (!balao.value) return; // quem já viu a apresentação não paga por ela
    if (vazio.value) sairLogo();
    else if (!soNaBarra) aparecer();
  };

  watch(
    [balao, () => toValue(pagina)],
    () => {
      vazio.value = false;
      jaSaiu = false;
      aparecer();
    },
    { immediate: true }
  );
  watch([comPonteiro, comFoco], sair);
  const soltar = useTimeoutFn(
    () => {
      comPonteiro.value = false;
    },
    SOLTOU,
    { immediate: false }
  );
  useEventListener(balao, 'pointerenter', () => {
    soltar.stop();
    comPonteiro.value = true;
  });
  useEventListener(balao, ['pointerleave', 'pointercancel'], () =>
    soltar.start()
  );
  // Quem usa o teclado na página (Tab, setas, Page Up) não espera o mouse esquecido no balão.
  useEventListener(window, 'keydown', evento => {
    if (!balao.value?.contains(evento.target)) comPonteiro.value = false;
  });
  useMutationObserver(
    computed(() => (toValue(ativo) ? document.body : null)),
    mudancas => mudou(mudancas.every(m => barraLateral()?.contains(m.target))),
    {
      childList: true,
      subtree: true,
      characterData: true,
      attributeFilter: ['class', 'style', 'open'],
    }
  );
  // Rolar, deslizar (gaveta, janela) e a imagem que carrega mexem na tela sem mudar o HTML.
  useEventListener(window, 'resize', () => mudou());
  useEventListener(
    document,
    ['scroll', 'transitionend', 'animationend', 'load'],
    evento => mudou(evento.composedPath().includes(barraLateral())),
    { capture: true, passive: true }
  );

  return vazio;
}
