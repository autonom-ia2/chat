// #4222 — a leitura do PDF que passa de DEMORA_MS: a tela troca a frase para a
// pessoa saber que continua lendo. `lendo` é um getter.
import { onScopeDispose, ref, watch } from 'vue';

const DEMORA_MS = 30 * 1000;

export const useLeituraDemorada = lendo => {
  const demorando = ref(false);
  let relogio = null;
  const parar = () => clearTimeout(relogio);

  watch(
    lendo,
    agora => {
      parar();
      demorando.value = false;
      if (!agora) return;
      relogio = setTimeout(() => {
        demorando.value = true;
      }, DEMORA_MS);
    },
    { immediate: true }
  );
  onScopeDispose(parar);
  return demorando;
};
