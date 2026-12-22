<script setup>
// #4009 — selo "Pessoa próxima", ao lado do "Cliente" (CustomerBadge): quem abre a conversa sabe antes de escrever. Na
// lista vale o nome curto, e o leitor de tela ouve o inteiro. O servidor só manda a relação com a chave da conta ligada.
import { useI18n } from 'vue-i18n';
import { ehProxima } from './relacaoDoContato';

defineProps({
  contact: { type: Object, default: null },
  curto: { type: Boolean, default: false },
});

const { t } = useI18n();
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <span
    v-if="ehProxima(contact)"
    class="inline-flex shrink-0 items-center gap-1 whitespace-nowrap rounded-md bg-n-violet-3 px-1.5 align-middle text-xs font-medium normal-case leading-5 text-n-violet-11"
    :title="curto ? t('PESSOA_PROXIMA.SELO.COMPLETO') : undefined"
    data-selo-proxima
  >
    <span
      class="i-lucide-heart-handshake size-3.5 shrink-0"
      aria-hidden="true"
    />
    <template v-if="curto">
      <span aria-hidden="true">{{ t('PESSOA_PROXIMA.SELO.CURTO') }}</span>
      <span class="sr-only">{{ t('PESSOA_PROXIMA.SELO.COMPLETO') }}</span>
    </template>
    <template v-else>{{ t('PESSOA_PROXIMA.SELO.COMPLETO') }}</template>
  </span>
</template>
