import { onBeforeUnmount, onMounted, ref, watch } from 'vue';

// As peças de uma cena entram uma por vez. `atrasos` tem a espera de cada uma,
// em ms. Com `parado` verdadeiro, aparece tudo de uma vez.
export const useAparecer = (atrasos, parado, { aoTerminar } = {}) => {
  const mostradas = ref(0);
  let relogio = null;
  let terminou = false;

  const terminar = () => {
    if (terminou) return;
    terminou = true;
    aoTerminar?.();
  };

  const proxima = () => {
    const lista = atrasos();
    if (mostradas.value >= lista.length) {
      terminar();
      return;
    }
    relogio = setTimeout(() => {
      mostradas.value += 1;
      proxima();
    }, lista[mostradas.value]);
  };

  const mostrarTudo = () => {
    clearTimeout(relogio);
    mostradas.value = Infinity;
    terminar();
  };

  onMounted(() => (parado() ? mostrarTudo() : proxima()));
  watch(parado, valor => valor && mostrarTudo());
  onBeforeUnmount(() => clearTimeout(relogio));

  return { mostradas };
};
