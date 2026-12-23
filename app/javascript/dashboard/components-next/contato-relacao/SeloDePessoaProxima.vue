<script setup>
// #4009 — selo "Pessoa próxima", no jeito do "Cliente" (CustomerBadge): quem abre a conversa sabe antes de escrever.
// Sempre o nome inteiro: "Próxima", numa lista com "Para pegar", se lê como a próxima da fila. O servidor só manda a
// relação com a chave da conta ligada.
import { useI18n } from 'vue-i18n';
import { ehProxima } from './relacaoDoContato';

defineProps({
  contact: { type: Object, default: null },
});

const { t } = useI18n();
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <span
    v-if="ehProxima(contact)"
    class="inline-flex shrink-0 items-center gap-1 whitespace-nowrap rounded-md bg-n-violet-3 px-1.5 align-middle text-xs font-medium normal-case leading-5 text-n-violet-11"
    data-selo-proxima
  >
    <span
      class="i-lucide-heart-handshake size-3.5 shrink-0"
      aria-hidden="true"
    />
    {{ t('PESSOA_PROXIMA.SELO') }}
  </span>
</template>
