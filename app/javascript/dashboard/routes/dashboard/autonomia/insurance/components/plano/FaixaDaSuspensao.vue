<script setup>
import { useI18n } from 'vue-i18n';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useQuemAdministraAConta } from '../agente/useQuemAdministraAConta';
import FaleComAGente from './FaleComAGente.vue';

// #3719 PR 3c — a Cotação suspensa pela Hub2You (o bloqueio do super admin): a página continua abrindo para dizer o que
// aconteceu, o que acontece com as cotações que já tinham começado (decisão 16: terminam e chegam ao cliente), que
// nada é cobrado, e com quem falar para voltar. Sem jargão e sem beco sem saída.
// `comTitulo`: na tela antiga, o topo não diz que a Cotação está suspensa. `comAgente`: sem agente não há cotação em
// andamento para falar dela, nem cliente que passou para a equipe. Quem não administra a conta também pode falar com a
// gente, e lê o nome de quem administra, para avisar.
defineProps({
  comTitulo: { type: Boolean, default: false },
  comAgente: { type: Boolean, default: false },
});

const { t } = useI18n();
const { isAdmin } = useAdmin();
const { nomes } = useQuemAdministraAConta();
const S = 'INSURANCE.PLANO.SUSPENSA';
</script>

<template>
  <div
    data-cotacao-suspensa
    role="alert"
    class="flex flex-col gap-4 p-5 shadow-sm sm:flex-row sm:items-start rounded-2xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-weak"
  >
    <span
      class="flex items-center justify-center rounded-xl size-11 shrink-0 bg-n-amber-3 text-n-amber-11"
      aria-hidden="true"
    >
      <span class="i-lucide-circle-pause size-5" />
    </span>
    <div class="flex flex-col flex-1 min-w-0 gap-2 text-base">
      <h2 v-if="comTitulo" class="m-0 text-lg font-semibold">
        {{ t(`${S}.TITULO`) }}
      </h2>
      <p class="m-0 text-lg font-semibold">{{ t(`${S}.PASSO`) }}</p>
      <p class="m-0 text-n-slate-11">
        {{ comAgente ? t(`${S}.TEXTO`) : t(`${S}.TEXTO_SEM_AGENTE`) }}
      </p>
      <p v-if="comAgente" data-cotacoes-andando class="m-0 text-n-slate-11">
        {{ t(`${S}.ANDAMENTO`) }}
      </p>
      <p v-if="!isAdmin" data-avise-quem-administra class="m-0">
        {{
          nomes
            ? t(`${S}.QUEM_ADMINISTRA`, { nomes })
            : t(`${S}.QUEM_ADMINISTRA_GERAL`)
        }}
      </p>
      <FaleComAGente motivo="suspensa" class="mt-1" />
    </div>
  </div>
</template>
