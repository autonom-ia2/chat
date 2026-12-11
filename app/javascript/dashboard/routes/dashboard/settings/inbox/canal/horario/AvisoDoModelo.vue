<script setup>
// #3669 — o aviso da Meta sobre a pergunta da pesquisa no WhatsApp: em que pé está e o que fazer. Em análise ou
// recusada, ele fica logo abaixo da chave (a chave ligada não quer dizer que a pesquisa está indo).
import { useI18n } from 'vue-i18n';
import { SITUACAO_DO_MODELO } from './mensagensDoCanal';

defineProps({
  avisoDoModelo: { type: String, required: true },
});
const emit = defineEmits(['lerDeNovo']);
const { t } = useI18n();
const NS = 'HORARIO_DO_CANAL.PARTE.PESQUISA';
</script>

<template>
  <div
    class="flex items-start gap-3 p-4 rounded-xl"
    :class="
      avisoDoModelo === SITUACAO_DO_MODELO.RECUSADO
        ? 'bg-n-amber-2 ring-1 ring-inset ring-n-amber-6'
        : 'bg-n-blue-2 ring-1 ring-inset ring-n-blue-6'
    "
    role="status"
    :data-aviso-do-modelo="avisoDoModelo"
  >
    <span
      class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1"
      :class="
        avisoDoModelo === SITUACAO_DO_MODELO.RECUSADO
          ? 'text-n-amber-11'
          : 'text-n-blue-11'
      "
      aria-hidden="true"
    >
      <span class="i-lucide-info size-4" />
    </span>
    <div class="flex flex-col gap-0.5 min-w-0">
      <p class="m-0 text-base font-semibold text-n-slate-12">
        {{ t(`${NS}.META.TITULO`) }}
      </p>
      <p class="m-0 text-sm text-n-slate-11">
        <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
        {{ t(`${NS}.META.${avisoDoModelo}`) }}
      </p>
      <button
        v-if="avisoDoModelo === 'SEM_LEITURA'"
        type="button"
        data-ler-de-novo
        class="inline-flex items-center self-start px-1 text-sm font-semibold underline rounded-md min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="emit('lerDeNovo')"
      >
        {{ t(`${NS}.META.LER_DE_NOVO`) }}
      </button>
    </div>
  </div>
</template>
