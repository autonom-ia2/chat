<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { oQueFalta } from '../../carteira/oportunidades';
import { chaveDoTipo, iconeDoTipo } from '../../carteira/tiposDeSeguro';

// #4144 — embaixo dos seguros da ficha: o que a pessoa (ou a empresa) ainda não
// tem com a corretora. É leitura: ajuda quem está atendendo a lembrar do que
// oferecer. Tem tudo, ou não tem seguro nenhum na ficha: a peça não existe.
const props = defineProps({
  seguros: { type: Array, required: true },
  daEmpresa: { type: Boolean, default: false },
  agora: { type: Number, default: () => Date.now() },
});

const { t } = useI18n();
const faltam = computed(() =>
  oQueFalta(props.seguros, { daEmpresa: props.daEmpresa, agora: props.agora })
);
</script>

<template>
  <div
    v-if="faltam.length"
    data-carteira="ainda-nao-tem"
    class="flex flex-wrap items-center pt-4 mt-4 border-t gap-x-4 gap-y-2 border-n-weak"
  >
    <p class="w-full m-0 text-sm md:w-auto text-n-slate-11">
      {{ t('RELACIONAMENTOS_OPORTUNIDADES.FICHA.AINDA_NAO_TEM') }}
    </p>
    <ul class="flex flex-wrap p-0 m-0 list-none gap-x-4 gap-y-2">
      <li
        v-for="tipo in faltam"
        :key="tipo"
        :data-falta="tipo"
        class="inline-flex items-center gap-2 text-base font-medium text-n-slate-12"
      >
        <span
          aria-hidden="true"
          class="size-4 shrink-0 text-n-slate-11"
          :class="iconeDoTipo(tipo)"
        />
        {{ t(chaveDoTipo(tipo)) }}
      </li>
    </ul>
  </div>
</template>
