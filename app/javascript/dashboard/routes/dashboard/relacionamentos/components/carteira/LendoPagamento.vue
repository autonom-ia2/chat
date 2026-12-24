<script setup>
import { useId } from 'vue';
import { useI18n } from 'vue-i18n';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

// #4146 — o lugar do "Pagamento" na gaveta enquanto a apólice é lida
// (carteira/usePagamentoEmLeitura.js).
const { t } = useI18n();
const idDoTitulo = useId();
</script>

<template>
  <section
    data-carteira="lendo-pagamento"
    :aria-labelledby="idDoTitulo"
    class="flex flex-col gap-4"
  >
    <h3 :id="idDoTitulo" class="m-0 text-base font-semibold text-n-slate-12">
      {{ t('PAGAMENTO_DO_SEGURO.TITULO') }}
    </h3>
    <p
      role="status"
      class="flex items-start gap-2 m-0 text-base leading-6 text-pretty text-n-slate-11"
    >
      <Spinner :size="20" aria-hidden="true" class="mt-0.5 shrink-0 stroke-2" />
      {{ t('PAGAMENTO_DO_SEGURO.LENDO') }}
    </p>
  </section>
</template>
