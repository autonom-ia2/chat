<script setup>
// A imagem anexada e ainda não enviada, com "Marcar" e o x (#3328). Tocar na miniatura
// também abre. Só PNG e JPEG usam esta ficha (podeMarcar).
import { useI18n } from 'vue-i18n';
import { formatBytes } from 'shared/helpers/FileHelper';
import Icon from 'next/icon/Icon.vue';

defineProps({
  nome: { type: String, required: true },
  tamanho: { type: Number, default: 0 },
  miniatura: { type: String, required: true },
  marcada: { type: Boolean, default: false },
});
const emit = defineEmits(['marcar', 'remover']);
const { t } = useI18n();

const FOCO =
  'outline-none focus-visible:ring-2 focus-visible:ring-n-brand focus-visible:ring-inset';
</script>

<template>
  <div
    class="flex items-center w-full max-w-[20rem] h-14 rounded-lg border border-n-weak bg-n-slate-3 text-n-slate-12"
    data-ficha-da-imagem
  >
    <button
      type="button"
      tabindex="-1"
      aria-hidden="true"
      class="grid place-content-center size-14 shrink-0 p-0"
      @click="emit('marcar')"
    >
      <img
        :src="miniatura"
        alt=""
        class="object-cover size-11 rounded-md border border-n-weak"
      />
    </button>
    <span class="flex flex-col flex-1 min-w-0 pe-1">
      <span class="text-sm font-medium leading-5 truncate" :title="nome">
        {{ nome }}
      </span>
      <span
        v-if="marcada"
        class="text-xs font-medium leading-4 truncate text-n-teal-11"
        data-marcada
      >
        {{ t('CONVERSA_CANAL.MARCAR.MARCADA') }}
      </span>
      <span v-else class="text-xs leading-4 truncate text-n-slate-11">
        {{ formatBytes(tamanho, 0) }}
      </span>
    </span>
    <button
      type="button"
      class="inline-flex items-center gap-1.5 h-11 px-3 shrink-0 rounded-lg text-sm font-medium text-n-blue-11 [@media(hover:hover)]:hover:bg-n-alpha-2"
      :class="FOCO"
      :aria-label="t('CONVERSA_CANAL.MARCAR.ABRIR_NOME', { nome })"
      data-marcar-imagem
      @click="emit('marcar')"
    >
      <Icon icon="i-lucide-pencil" class="size-4" />
      {{ t('CONVERSA_CANAL.MARCAR.ABRIR') }}
    </button>
    <button
      type="button"
      class="grid place-content-center size-11 shrink-0 p-0 me-1 rounded-lg text-n-slate-11 [@media(hover:hover)]:hover:bg-n-alpha-2"
      :class="FOCO"
      :aria-label="t('CONVERSA_CANAL.MARCAR.REMOVER_NOME', { nome })"
      data-remover-imagem
      @click="emit('remover')"
    >
      <Icon icon="i-lucide-x" class="size-4" />
    </button>
  </div>
</template>
