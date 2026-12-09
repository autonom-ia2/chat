<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { CALL_KIND } from './constants';

const props = defineProps({
  kind: {
    type: String,
    required: true,
  },
});

const { t } = useI18n();

// #3508: rótulo no singular (é uma ligação só), em chave do fork; escrito por extenso para a trava de i18n.
const KIND_CONFIG = {
  [CALL_KIND.ONGOING]: {
    rotulo: () => t('LIGACAO_NO_PAINEL.PAGINA.SELO_EM_ANDAMENTO'),
    icon: 'i-lucide-phone-call',
    class: 'bg-n-teal-3 text-n-teal-11',
  },
  [CALL_KIND.INCOMING]: {
    rotulo: () => t('LIGACAO_NO_PAINEL.PAGINA.SELO_RECEBIDA'),
    icon: 'i-lucide-phone-incoming',
    class: 'bg-n-slate-3 text-n-slate-11',
  },
  [CALL_KIND.OUTGOING]: {
    rotulo: () => t('LIGACAO_NO_PAINEL.PAGINA.SELO_FEITA'),
    icon: 'i-lucide-phone-outgoing',
    class: 'bg-n-slate-3 text-n-slate-11',
  },
  [CALL_KIND.MISSED]: {
    rotulo: () => t('LIGACAO_NO_PAINEL.PAGINA.SELO_PERDIDA'),
    icon: 'i-lucide-phone-missed',
    class: 'bg-n-ruby-3 text-n-ruby-11',
  },
  [CALL_KIND.NO_REPLY]: {
    rotulo: () => t('LIGACAO_NO_PAINEL.PAGINA.SELO_SEM_RESPOSTA'),
    icon: 'i-lucide-phone-outgoing',
    class: 'bg-n-amber-3 text-n-amber-11',
  },
  [CALL_KIND.FAILED]: {
    rotulo: () => t('LIGACAO_NO_PAINEL.PAGINA.SELO_FALHOU'),
    icon: 'i-lucide-phone-off',
    class: 'bg-n-ruby-3 text-n-ruby-11',
  },
};

const config = computed(() => KIND_CONFIG[props.kind]);
</script>

<template>
  <span
    class="inline-flex items-center justify-center min-w-20 gap-1.5 h-6 px-2 rounded-md text-label-small whitespace-nowrap shrink-0"
    :class="config.class"
  >
    <Icon :icon="config.icon" class="size-3 flex-shrink-0" />
    <span>{{ config.rotulo() }}</span>
  </span>
</template>
