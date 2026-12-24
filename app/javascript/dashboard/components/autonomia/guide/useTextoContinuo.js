import { onBeforeUnmount, ref, watch } from 'vue';

// #4083 — o texto chega em blocos, e a tela o mostra correndo: a cada instante,
// uma parte do que falta, sempre em palavras inteiras (palavra pela metade pula de
// linha quando cresce). Quanto mais falta, mais rápido, para nunca atrasar.
// Quem pediu menos movimento vê os blocos como chegam.
const INSTANTE_MS = 40;
const PARTES = 5;
// A última palavra espera o resto dela por este tanto de instantes.
const ESPERA_DA_PALAVRA = 8;

const semMovimento = () =>
  window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches === true;

// Onde termina a palavra que passa por `corte`; -1 se ela ainda está chegando.
const fimDaPalavra = (texto, corte) => {
  const fins = [' ', '\n']
    .map(espaco => texto.indexOf(espaco, corte))
    .filter(posicao => posicao >= 0);
  return fins.length ? Math.min(...fins) : -1;
};

export const useTextoContinuo = alvo => {
  const mostrado = ref('');
  let relogio = null;
  let esperando = 0;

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
    const fim = fimDaPalavra(inteiro, corte);
    esperando = fim < 0 ? esperando + 1 : 0;
    if (fim >= 0) mostrado.value = inteiro.slice(0, fim);
    else if (esperando > ESPERA_DA_PALAVRA) mostrado.value = inteiro;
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
