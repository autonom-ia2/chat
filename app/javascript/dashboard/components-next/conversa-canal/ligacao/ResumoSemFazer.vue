<script setup>
// O resumo da ligação não saiu ("não deu") ou nunca foi feito ("sem resumo"): o aviso e o caminho na mesma linha,
// "Tentar de novo" ou "Resumir". Vale para a gravação (#3508) e para as falas da agente de IA sem gravação (#3606).
// Quem usa pede pelo useResumoPedido e passa o andamento do pedido.
import { useI18n } from 'vue-i18n';
import Icon from 'dashboard/components-next/icon/Icon.vue';

defineProps({
  // nao_deu | sem_resumo
  resumo: { type: String, required: true },
  pedindo: { type: Boolean, default: false },
  pedidoFalhou: { type: Boolean, default: false },
  // O servidor aceitou um pedido desta tela e o resumo voltou a "não deu": diz que tentou.
  tentou: { type: Boolean, default: false },
});
const emit = defineEmits(['tentar']);

const { t } = useI18n();
</script>

<template>
  <p
    class="m-0 flex items-start gap-1.5 text-[13px] leading-[18px] text-[#3B3B3B] dark:text-[#D1D1D1]"
    role="status"
    data-resumo-nao-deu
  >
    <Icon
      icon="i-lucide-sparkles"
      class="size-4 shrink-0 mt-px text-[#008069] dark:text-[#21C063]"
    />
    <span class="flex flex-wrap items-baseline gap-x-1">
      <template v-if="pedidoFalhou">
        {{ t('LIGACAO_NO_PAINEL.GRAVACAO.TENTAR_FALHOU') }}
      </template>
      <template v-else-if="tentou && resumo === 'nao_deu'">
        {{ t('LIGACAO_NO_PAINEL.CONVERSA.NAO_DEU_DE_NOVO') }}
      </template>
      <template v-else-if="resumo === 'sem_resumo'">
        {{ t('LIGACAO_NO_PAINEL.GRAVACAO.SEM_RESUMO') }}
      </template>
      <template v-else>
        {{ t('LIGACAO_NO_PAINEL.GRAVACAO.NAO_DEU') }}
      </template>
      <button
        type="button"
        class="inline-flex items-center min-h-11 -my-3 px-0 bg-transparent text-[14px] font-medium text-[#008069] dark:text-[#21C063] disabled:opacity-60"
        :disabled="pedindo"
        :aria-busy="pedindo"
        data-tentar-de-novo
        @click="emit('tentar')"
      >
        {{
          resumo === 'sem_resumo'
            ? t('LIGACAO_NO_PAINEL.GRAVACAO.RESUMIR')
            : t('LIGACAO_NO_PAINEL.GRAVACAO.TENTAR_DE_NOVO')
        }}
      </button>
    </span>
  </p>
</template>
