<script setup>
import { usePolicy } from 'dashboard/composables/usePolicy';
import { INBOX_PERMISSIONS } from 'dashboard/constants/permissions';

// #3471 — a automação depende do horário de atendimento, mas a caixa não tem
// horário: sem ele a caixa nunca fica "fora do horário". Diz isso, nomeia a
// caixa e, para quem pode abrir a tela da caixa, leva até o horário dela; para
// os outros, diz quem pede.
defineProps({
  // [{ id, nome }]: as caixas sem horário que a automação alcança.
  caixas: { type: Array, required: true },
});

const { checkPermissions } = usePolicy();
const podeAbrir = checkPermissions(['administrator', ...INBOX_PERMISSIONS]);
</script>

<template>
  <div
    data-aviso-de-horario
    role="status"
    class="flex flex-col gap-2 p-4 text-[0.9375rem] rounded-2xl bg-n-amber-3 text-n-amber-12"
  >
    <p class="flex items-center gap-2 mb-0 font-semibold">
      <span class="i-lucide-clock size-5 shrink-0" aria-hidden="true" />
      {{ $t('AUTOMACAO_LIVRE.SEM_HORARIO.TITULO', caixas.length) }}
    </p>
    <p class="mb-0">
      {{ $t('AUTOMACAO_LIVRE.SEM_HORARIO.TEXTO', caixas.length) }}
    </p>
    <ul class="flex flex-col gap-1 m-0 list-none">
      <li v-for="caixa in caixas" :key="caixa.id">
        <router-link
          v-if="podeAbrir"
          data-definir-horario
          :to="{
            name: 'settings_inbox_show',
            params: { inboxId: caixa.id, tab: 'business-hours' },
          }"
          class="inline-flex items-center min-h-11 font-semibold underline"
        >
          {{ $t('AUTOMACAO_LIVRE.SEM_HORARIO.DEFINIR', { nome: caixa.nome }) }}
        </router-link>
        <span v-else data-pedir-horario>
          {{ $t('AUTOMACAO_LIVRE.SEM_HORARIO.PEDIR', { nome: caixa.nome }) }}
        </span>
      </li>
    </ul>
  </div>
</template>
