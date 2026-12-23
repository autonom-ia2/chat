<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import TituloDaCena from './TituloDaCena.vue';
import { useAparecer } from './useAparecer';
import { barra, linhasDaSemana } from './semana';
import { useTextoDoHorario } from './useTextoDoHorario';

// O horário e as etiquetas, com a mensagem que cairia em cada uma.
const props = defineProps({
  horario: { type: Object, default: null },
  etiquetas: { type: Array, required: true },
  parado: { type: Boolean, default: false },
});

const emit = defineEmits(['pronta', 'apontar']);

const { t } = useI18n();
const { textoDosDias, textoDasHoras } = useTextoDoHorario();
const pecas = ref([]);

const linhas = computed(() => linhasDaSemana(props.horario?.dias || []));

const { mostradas } = useAparecer(
  () => [...linhas.value, ...props.etiquetas].map(() => 550),
  () => props.parado,
  { aoTerminar: () => emit('pronta') }
);
const apareceu = ordem =>
  mostradas.value > ordem
    ? 'opacity-100 translate-y-0'
    : 'opacity-0 translate-y-3';

watch(mostradas, async valor => {
  if (!Number.isFinite(valor)) return;
  await nextTick();
  emit('apontar', { el: pecas.value[valor - 1] });
});

const CARTAO =
  'rounded-2xl border border-n-weak bg-n-solid-1 p-4 shadow-sm dark:border-n-strong dark:bg-n-solid-2 md:p-6 md:baixa:px-6 md:baixa:py-4 max-md:baixa:py-2';
const ROTULO =
  'mb-0 flex items-center gap-2 text-base font-semibold text-n-slate-12';
</script>

<template>
  <div>
    <TituloDaCena>
      {{ t('ONBOARDING_TRAIL.COM_GUIA.LOJA.TITULO') }}
    </TituloDaCena>
    <div
      class="mt-6 grid gap-4 md:mt-8 md:gap-6 md:baixa:mt-4 max-md:baixa:mt-4"
      :class="{ 'md:grid-cols-2': linhas.length && etiquetas.length }"
    >
      <section v-if="linhas.length" :class="CARTAO">
        <h2 :class="ROTULO">
          <span
            class="i-lucide-clock size-5 text-n-blue-11"
            aria-hidden="true"
          />
          {{ t('ONBOARDING_TRAIL.COM_GUIA.LOJA.HORARIO') }}
        </h2>
        <ul
          class="m-0 mt-2 grid list-none grid-cols-[auto_1fr_auto] gap-x-3 p-0 md:gap-x-4 max-md:baixa:mt-1"
        >
          <li
            v-for="(linha, indice) in linhas"
            :key="linha.de"
            :ref="el => (pecas[indice] = el)"
            class="col-span-3 grid min-h-9 grid-cols-subgrid items-center text-[0.9375rem] text-n-slate-12 transition duration-500 ease-out motion-reduce:transition-none max-md:baixa:min-h-7"
            :class="[apareceu(indice), { 'md:min-h-11': linhas.length < 5 }]"
          >
            <span>{{ textoDosDias(linha) }}</span>
            <span
              class="relative h-3 overflow-hidden rounded-md bg-n-slate-3 dark:bg-n-slate-5"
              aria-hidden="true"
            >
              <span
                class="absolute inset-y-0 rounded-md bg-n-brand transition-[width] duration-700 ease-out motion-reduce:transition-none"
                :style="{
                  ...barra(linha),
                  ...(mostradas > indice ? {} : { width: '0%' }),
                }"
              />
            </span>
            <b class="whitespace-nowrap text-end font-semibold">
              {{ textoDasHoras(linha) }}
            </b>
          </li>
        </ul>
      </section>

      <section v-if="etiquetas.length" :class="CARTAO">
        <h2 :class="ROTULO">
          <span class="i-lucide-tag size-5 text-n-blue-11" aria-hidden="true" />
          {{ t('ONBOARDING_TRAIL.COM_GUIA.LOJA.ETIQUETAS') }}
        </h2>
        <ul
          class="m-0 mt-2 grid list-none gap-2 p-0 md:mt-4 md:gap-3 max-md:baixa:mt-1"
        >
          <li
            v-for="(etiqueta, indice) in etiquetas"
            :key="etiqueta.id"
            :ref="el => (pecas[linhas.length + indice] = el)"
            class="flex min-h-8 items-center justify-between gap-3 text-[0.9375rem] text-n-slate-12 transition duration-500 ease-out motion-reduce:transition-none"
            :class="apareceu(linhas.length + indice)"
          >
            <span class="min-w-0">{{ etiqueta.exemplo }}</span>
            <span
              class="flex shrink-0 items-center gap-2 whitespace-nowrap rounded-full border border-n-weak px-3 dark:border-n-strong py-1"
            >
              <span
                class="size-2.5 rounded-full"
                :style="{ backgroundColor: etiqueta.cor }"
                aria-hidden="true"
              />
              {{ etiqueta.nome }}
            </span>
          </li>
        </ul>
      </section>
    </div>
  </div>
</template>
