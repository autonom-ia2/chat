<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import TituloDaCena from './TituloDaCena.vue';
import { useAparecer } from './useAparecer';

// O funil da empresa: as etapas entram e um cliente de exemplo anda por elas.
// O exemplo é só da tela; nenhum card é criado.
const props = defineProps({
  funil: { type: Object, required: true },
  parado: { type: Boolean, default: false },
});

const emit = defineEmits(['pronta', 'apontar']);

const { t } = useI18n();
const colunas = ref([]);
const cliente = ref(null);
const mudadas = ref([]);

const etapas = computed(() => props.funil.etapas);
const total = computed(() => etapas.value.length);

const { mostradas } = useAparecer(
  () => [
    ...etapas.value.map(() => 550),
    ...etapas.value.slice(1).map(() => 1100),
  ],
  () => props.parado,
  { aoTerminar: () => emit('pronta') }
);

// O cartão nasce de novo em cada coluna: o que sai avisa com null, fora de ordem.
const guardarCliente = el => {
  if (el) cliente.value = el;
};

const posicao = computed(() =>
  Math.max(Math.min(mostradas.value - total.value, total.value - 1), 0)
);

// No celular a etapa é uma linha baixa: o ponteiro para embaixo dela.
const LINHA_BAIXA = 100;
const apontar = indice => {
  const el = colunas.value[indice];
  emit('apontar', {
    el,
    x: 0.72,
    y: el?.offsetHeight > LINHA_BAIXA ? 0.65 : 1,
  });
};

const semMovimento = () =>
  window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches;

// O cartão muda de coluna de verdade; a animação sai de onde ele estava.
watch(
  posicao,
  async () => {
    const antes = cliente.value?.getBoundingClientRect();
    await nextTick();
    const depois = cliente.value?.getBoundingClientRect();
    if (antes && depois && !semMovimento()) {
      cliente.value.animate?.(
        [
          {
            transform: `translate(${antes.left - depois.left}px, ${antes.top - depois.top}px)`,
          },
          { transform: 'none' },
        ],
        { duration: 800, easing: 'cubic-bezier(.3,.8,.3,1)' }
      );
    }
    apontar(posicao.value);
  },
  { flush: 'pre' }
);

// Ela pediu para trocar uma etapa: a nova fica marcada.
watch(etapas, async (novas, antigas) => {
  mudadas.value = novas.filter(nome => !antigas.includes(nome));
  if (!mudadas.value.length) return;
  await nextTick();
  apontar(novas.indexOf(mudadas.value[0]));
});
</script>

<template>
  <div>
    <TituloDaCena>
      {{ t('ONBOARDING_TRAIL.COM_GUIA.FUNIL.TITULO') }}
    </TituloDaCena>
    <ol
      class="m-0 mt-6 grid list-none gap-2 p-0 md:mt-8 md:auto-cols-fr md:grid-flow-col md:gap-3 md:baixa:mt-4 max-md:baixa:mt-4"
    >
      <li
        v-for="(etapa, indice) in etapas"
        :key="indice"
        :ref="el => (colunas[indice] = el)"
        class="flex min-h-14 items-center justify-between gap-3 rounded-xl px-4 py-1 transition duration-500 ease-out motion-reduce:transition-none md:block md:min-h-[14.5rem] md:px-3 md:py-4 md:baixa:min-h-[12.5rem] max-md:baixa:min-h-12"
        :class="[
          mostradas > indice
            ? 'opacity-100 translate-y-0'
            : 'opacity-0 translate-y-3',
          mudadas.includes(etapa)
            ? 'bg-n-blue-3 ring-2 ring-n-brand'
            : 'bg-n-slate-3',
        ]"
      >
        <h2
          class="mb-0 min-w-0 break-words text-base font-semibold leading-tight text-n-slate-12 md:min-h-11 md:text-[0.9375rem]"
        >
          {{ etapa }}
        </h2>
        <p
          v-if="funil.exemplo && indice === posicao"
          :ref="guardarCliente"
          class="relative z-[2] mb-0 shrink-0 rounded-[0.625rem] border border-n-weak bg-n-solid-1 px-3 py-2 text-sm text-n-slate-12 shadow-md md:shrink md:p-3"
        >
          {{ funil.exemplo.cliente }}
          <span class="hidden text-n-slate-11 md:block">
            {{ funil.exemplo.pedido }}
          </span>
        </p>
      </li>
    </ol>
  </div>
</template>
