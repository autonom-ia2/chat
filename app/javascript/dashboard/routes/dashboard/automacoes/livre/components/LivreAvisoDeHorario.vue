<script setup>
// #3471 — a automação olha "dentro do horário de atendimento", mas a caixa não
// tem horário: sem ele a caixa conta como sempre aberta e "fora do horário"
// nunca acontece. Diz isso, nomeia a caixa e leva até a tela do horário dela.
defineProps({
  // [{ id, nome }]: as caixas sem horário que a automação alcança.
  caixas: { type: Array, required: true },
});
</script>

<template>
  <div
    data-aviso-de-horario
    role="status"
    class="flex flex-col gap-2 p-4 text-[0.9375rem] rounded-2xl bg-n-amber-3 text-n-amber-12"
  >
    <p class="mb-0 font-semibold">
      {{ $t('AUTOMACAO_LIVRE.SEM_HORARIO.TITULO') }}
    </p>
    <p class="mb-0">
      {{ $t('AUTOMACAO_LIVRE.SEM_HORARIO.TEXTO', caixas.length) }}
    </p>
    <ul class="flex flex-col gap-1 m-0 list-none">
      <li v-for="caixa in caixas" :key="caixa.id">
        <router-link
          data-definir-horario
          :to="{
            name: 'settings_inbox_show',
            params: { inboxId: caixa.id, tab: 'business-hours' },
          }"
          class="inline-flex items-center min-h-11 font-semibold underline"
        >
          {{ $t('AUTOMACAO_LIVRE.SEM_HORARIO.DEFINIR', { nome: caixa.nome }) }}
        </router-link>
      </li>
    </ul>
    <p class="mb-0 text-sm">
      {{ $t('AUTOMACAO_LIVRE.SEM_HORARIO.SEM_ACESSO') }}
    </p>
  </div>
</template>
