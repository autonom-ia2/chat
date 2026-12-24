<script setup>
import { useI18n } from 'vue-i18n';

// Mais de uma empresa parecida: uma pergunta só, com o que foi achado.
const props = defineProps({
  candidatas: { type: Array, required: true },
});

const emit = defineEmits(['escolher', 'nenhuma']);

const { t } = useI18n();
const texto = chave =>
  t(
    `ONBOARDING_TRAIL.COM_GUIA.DUVIDA.${chave}${props.candidatas.length > 1 ? '' : '_UMA'}`
  );

const oQueE = candidata =>
  [candidata.atividade, candidata.cidade, candidata.uf]
    .filter(Boolean)
    .join(', ');
const OPCAO =
  'flex w-full items-center gap-2 rounded-2xl border border-n-weak bg-n-solid-1 px-4 py-3 text-start min-h-16 md:min-h-20 md:px-6 md:py-4 md:baixa:min-h-[4.5rem] md:baixa:py-3 hover:border-n-brand hover:bg-n-blue-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white motion-safe:animate-fade-in-up';
</script>

<template>
  <div>
    <h1
      class="mb-0 text-balance font-interDisplay text-[1.75rem] font-bold leading-tight tracking-tight text-white md:text-4xl max-md:baixa:text-2xl"
    >
      {{ texto('TITULO') }}
    </h1>
    <div class="mt-6 grid gap-3 md:mt-8 md:baixa:mt-4 max-md:baixa:mt-4">
      <button
        v-for="(candidata, posicao) in candidatas"
        :key="posicao"
        type="button"
        :class="OPCAO"
        @click="emit('escolher', posicao)"
      >
        <span
          class="i-lucide-store size-5 shrink-0 text-n-slate-11"
          aria-hidden="true"
        />
        <span class="min-w-0 flex-1 text-base text-n-slate-11">
          <b class="block text-lg font-semibold leading-6 text-n-slate-12">
            {{ candidata.nome }}
          </b>
          {{ oQueE(candidata) }}
        </span>
        <span
          class="i-lucide-chevron-right size-5 shrink-0 text-n-blue-11 rtl:rotate-180"
          aria-hidden="true"
        />
      </button>
      <button type="button" :class="OPCAO" @click="emit('nenhuma')">
        <span
          class="i-lucide-search size-5 shrink-0 text-n-slate-11"
          aria-hidden="true"
        />
        <span class="min-w-0 flex-1 text-base text-n-slate-11">
          <b class="block text-lg font-semibold leading-6 text-n-slate-12">
            {{ texto('NENHUMA') }}
          </b>
          {{ t('ONBOARDING_TRAIL.COM_GUIA.DUVIDA.NENHUMA_TEXTO') }}
        </span>
        <span
          class="i-lucide-chevron-right size-5 shrink-0 text-n-blue-11 rtl:rotate-180"
          aria-hidden="true"
        />
      </button>
    </div>
  </div>
</template>
