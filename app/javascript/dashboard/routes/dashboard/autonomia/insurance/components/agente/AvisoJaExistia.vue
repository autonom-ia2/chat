<script setup>
import { nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';
import { useCriarOAgente } from './useCriarOAgente';

// #3704 PR 2 (decisão 2) — o 409 da criação: a aba mostra o agente que já existia, e este aviso, em cima, diz que o
// que foi escrito não foi usado. O 409 fecha a gaveta e o botão que a abriu some com o topo de "sem agente": o foco
// vem para cá. Fica montado (v-show) para o estado da criação valer enquanto a aba está aberta.
const { t } = useI18n();
const { nome } = useAgenteDaCotacao();
const { jaExistia } = useCriarOAgente();

const aviso = ref(null);
watch(jaExistia, existia => {
  if (existia) nextTick(() => aviso.value?.focus());
});
</script>

<template>
  <div
    v-show="jaExistia"
    ref="aviso"
    data-ja-existia
    role="status"
    tabindex="-1"
    class="flex items-start gap-3 p-4 outline-none rounded-2xl bg-n-blue-2 ring-1 ring-inset ring-n-blue-6 focus-visible:ring-2 focus-visible:ring-n-blue-9"
  >
    <span
      aria-hidden="true"
      class="flex items-center justify-center text-white rounded-full shrink-0 size-7 bg-n-blue-9"
    >
      <span class="i-lucide-info size-4" />
    </span>
    <div class="flex flex-col gap-1 min-w-0">
      <p class="m-0 text-base font-semibold text-n-slate-12">
        {{ t('INSURANCE.AGENTE_CRIAR.JA_EXISTIA.TITULO', { agente: nome }) }}
      </p>
      <p class="m-0 text-sm text-n-slate-12">
        {{ t('INSURANCE.AGENTE_CRIAR.JA_EXISTIA.TEXTO', { agente: nome }) }}
      </p>
    </div>
  </div>
</template>
