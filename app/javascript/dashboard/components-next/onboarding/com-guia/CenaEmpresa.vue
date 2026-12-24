<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import LogoDaEmpresa from './LogoDaEmpresa.vue';
import { useAparecer } from './useAparecer';

// O Guia já chega sabendo quem é a empresa.
const props = defineProps({
  empresa: { type: Object, required: true },
  parado: { type: Boolean, default: false },
});

const emit = defineEmits(['pronta', 'naoEhMinha']);

const { t } = useI18n();

const lugar = computed(() =>
  [props.empresa.cidade, props.empresa.uf].filter(Boolean).join(', ')
);
const oQueFaz = computed(() => {
  const ramo = props.empresa.atividade || props.empresa.conta;
  if (!ramo || !lugar.value || !props.empresa.atividade)
    return ramo || lugar.value;
  return t('ONBOARDING_TRAIL.COM_GUIA.EMPRESA.RAMO_E_LUGAR', {
    ramo,
    lugar: lugar.value,
  });
});
const provas = computed(() =>
  [props.empresa.site && 'DO_SITE', props.empresa.cnpj && 'DO_CNPJ'].filter(
    Boolean
  )
);

const { mostradas } = useAparecer(
  () => [250, 350, 350, 350, 350],
  () => props.parado,
  { aoTerminar: () => emit('pronta') }
);
const entrada = ordem =>
  mostradas.value >= ordem
    ? 'opacity-100 translate-y-0'
    : 'opacity-0 translate-y-3';
const TRANSICAO =
  'transition duration-500 ease-out motion-reduce:transition-none';
</script>

<template>
  <div class="text-center text-white">
    <LogoDaEmpresa
      :nome="empresa.nome"
      :site="empresa.site"
      class="mx-auto size-[4.5rem] rounded-[1.25rem] text-2xl md:size-[5.5rem] md:rounded-3xl md:text-3xl"
      :class="[TRANSICAO, entrada(1)]"
    />
    <h1
      class="mb-0 mt-4 text-balance break-words font-interDisplay font-bold tracking-tight text-white md:mt-6 md:baixa:mt-4"
      :class="[
        TRANSICAO,
        entrada(2),
        empresa.nome.length > 22
          ? 'text-4xl md:text-5xl max-md:baixa:text-3xl'
          : 'text-5xl md:text-7xl max-md:baixa:text-[2.5rem]',
      ]"
    >
      {{ empresa.nome }}
    </h1>
    <p
      v-if="oQueFaz"
      class="mb-0 mt-2 text-balance text-xl text-white/85 md:text-2xl max-md:baixa:text-lg"
      :class="[TRANSICAO, entrada(3)]"
    >
      {{ oQueFaz }}
    </p>
    <ul
      v-if="provas.length"
      class="m-0 mt-6 flex list-none flex-wrap justify-center gap-4 p-0 text-[0.9375rem] text-white/85 md:mt-8 md:gap-6 md:baixa:mt-4"
      :class="[TRANSICAO, entrada(4)]"
    >
      <li v-for="prova in provas" :key="prova" class="flex items-center gap-2">
        <span class="i-lucide-check size-5 text-n-teal-8" aria-hidden="true" />
        {{ t(`ONBOARDING_TRAIL.COM_GUIA.EMPRESA.${prova}`) }}
      </li>
    </ul>
    <button
      type="button"
      class="mt-4 min-h-11 rounded-lg px-3 text-base font-medium text-white/85 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-white md:baixa:mt-2"
      :class="[TRANSICAO, entrada(5)]"
      @click="emit('naoEhMinha')"
    >
      {{ t('ONBOARDING_TRAIL.COM_GUIA.EMPRESA.NAO_E') }}
    </button>
  </div>
</template>
