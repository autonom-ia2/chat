<script setup>
// #3943 — em "Quem espera", grupo, lista de transmissão e canal do WhatsApp ficam de fora da lista: ninguém ali é
// cliente esperando resposta. Este botão, na linha das pílulas, traz os grupos de volta e esconde de novo. O mesmo
// botão troca de nome, então o foco não se perde.
import { useI18n } from 'vue-i18n';

defineProps({
  mostrando: { type: Boolean, default: false },
});
const emit = defineEmits(['alternar']);
const { t } = useI18n();
</script>

<template>
  <button
    type="button"
    data-botao-de-grupos
    class="relative inline-flex items-center flex-shrink-0 h-8 gap-1.5 px-[11px] text-sm font-medium border border-solid rounded-full whitespace-nowrap border-n-weak bg-n-alpha-1 text-n-slate-12 hover:border-n-slate-7 after:absolute after:-inset-y-1.5 after:inset-x-0 after:content-['']"
    @click="emit('alternar')"
  >
    <span class="i-lucide-users size-4 text-n-slate-11" aria-hidden="true" />
    {{
      mostrando
        ? t('LISTA_DE_CONVERSAS.GRUPOS.ESCONDER')
        : t('LISTA_DE_CONVERSAS.GRUPOS.MOSTRAR')
    }}
  </button>
</template>
