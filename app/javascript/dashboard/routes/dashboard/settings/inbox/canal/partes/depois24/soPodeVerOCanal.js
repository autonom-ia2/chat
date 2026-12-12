// #3669 — quem só pode ver o canal recebe as partes dentro de um fieldset travado (Settings.vue): os botões que abrem
// "Ajustar", "Mais tipos" e os números também travam. Para essa pessoa, o que estaria recolhido já vem aberto.
import { computed, inject, unref } from 'vue';

export const CANAL_SO_PODE_VER = 'canalSoPodeVer';

export const useSoPodeVerOCanal = () => {
  const valor = inject(CANAL_SO_PODE_VER, false);
  return computed(() => Boolean(unref(valor)));
};
