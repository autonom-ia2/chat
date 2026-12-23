import { onBeforeUnmount, ref, watch } from 'vue';

// #4083 — o texto chega em blocos, e a tela o mostra correndo: a cada instante,
// uma parte do que falta. Quanto mais falta, mais rápido, para nunca atrasar.
// Quem pediu menos movimento vê os blocos como chegam.
const INSTANTE_MS = 40;
const PARTES = 5;

const semMovimento = () =>
  window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches === true;

// Um emoji ocupa duas posições: nunca corta no meio dele.
const semCortarEmoji = (texto, corte) => {
  const codigo = texto.charCodeAt(corte - 1);
  return codigo >= 0xd800 && codigo <= 0xdbff ? corte + 1 : corte;
};

export const useTextoContinuo = alvo => {
  const mostrado = ref('');
  let relogio = null;

  const parar = () => {
    clearInterval(relogio);
    relogio = null;
  };

  const andar = () => {
    const inteiro = alvo();
    const falta = inteiro.length - mostrado.value.length;
    if (falta <= 0 || !inteiro.startsWith(mostrado.value)) {
      mostrado.value = inteiro;
      parar();
      return;
    }
    const corte = mostrado.value.length + Math.ceil(falta / PARTES);
    mostrado.value = inteiro.slice(0, semCortarEmoji(inteiro, corte));
  };

  watch(
    alvo,
    inteiro => {
      if (!inteiro || semMovimento()) {
        parar();
        mostrado.value = inteiro;
        return;
      }
      if (relogio) return;
      relogio = setInterval(andar, INSTANTE_MS);
      andar();
    },
    { immediate: true }
  );

  onBeforeUnmount(parar);

  return mostrado;
};
