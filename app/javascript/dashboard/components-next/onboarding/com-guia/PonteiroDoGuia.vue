<script setup>
import { nextTick, ref, watch } from 'vue';
import { useEventListener } from '@vueuse/core';
import { useI18n } from 'vue-i18n';

// O ponteiro do Guia: vai até o que ele está mexendo.
const props = defineProps({
  // { el, x, y }: a peça e em que ponto dela ele para (0 a 1).
  alvo: { type: Object, default: null },
  // A área da cena: ele não desce para cima da barra do Guia.
  palco: { type: Object, default: null },
});

const { t } = useI18n();
const raiz = ref(null);
const lugar = ref(null);

const LARGURA = 72;
const ALTURA = 56;

const medir = async () => {
  await nextTick();
  const base = raiz.value?.parentElement?.getBoundingClientRect();
  const palco = props.palco?.getBoundingClientRect?.();
  const peca = props.alvo?.el?.getBoundingClientRect?.();
  if (!base || !palco || !peca) {
    lugar.value = null;
    return;
  }
  const x = peca.left - base.left + peca.width * (props.alvo.x ?? 0.8);
  const y = peca.top - base.top + peca.height * (props.alvo.y ?? 1) - 4;
  lugar.value = {
    x: Math.min(x, base.width - LARGURA),
    y: Math.min(y, palco.bottom - base.top - ALTURA),
  };
};

watch(() => props.alvo, medir, { immediate: true });
useEventListener(window, 'resize', medir);
</script>

<template>
  <div
    ref="raiz"
    aria-hidden="true"
    class="pointer-events-none absolute left-0 top-0 z-10 transition-[transform,opacity] duration-700 ease-out motion-reduce:transition-none"
    :class="lugar ? 'opacity-100' : 'opacity-0'"
    :style="lugar && { transform: `translate(${lugar.x}px, ${lugar.y}px)` }"
  >
    <svg width="26" height="30" viewBox="0 0 26 30" class="block drop-shadow">
      <path
        d="M3 2 L23 17 L13.5 18.5 L9 27.5 Z"
        class="fill-[#ff7a4d] stroke-white"
        stroke-width="2.5"
        stroke-linejoin="round"
      />
    </svg>
    <span
      class="absolute left-5 top-6 rounded-md bg-[#ff7a4d] px-2 py-0.5 text-[0.8125rem] font-semibold text-[#3a1203]"
    >
      {{ t('ONBOARDING_TRAIL.COM_GUIA.GUIA') }}
    </span>
  </div>
</template>
