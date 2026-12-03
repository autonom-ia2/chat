<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import AgenteBotao from 'dashboard/routes/dashboard/autonomia/agentes/components/AgenteBotao.vue';

// #3317: o botão que procura os posts recém-publicados e, embaixo, o que ele achou (useAtualizarPosts). Vai dentro de uma
// linha `flex flex-wrap`: o botão ao lado do que já está nela, o texto na linha de baixo.
const props = defineProps({
  atualizando: { type: Boolean, default: false },
  resultado: { type: Object, default: null },
});
const emit = defineEmits(['atualizar']);

const { t } = useI18n();
const texto = computed(() => {
  if (!props.resultado) return '';
  const { tipo, quantos } = props.resultado;
  return t(`SEUS_POSTS.REFRESH.${tipo}`, { count: quantos || 0 }, quantos || 0);
});
</script>

<template>
  <div class="contents">
    <AgenteBotao
      data-atualizar-posts
      variante="contorno"
      icone="i-lucide-refresh-cw"
      class="shrink-0"
      :carregando="atualizando"
      @click="emit('atualizar')"
    >
      {{ t('SEUS_POSTS.REFRESH.BUTTON') }}
    </AgenteBotao>
    <p
      role="status"
      data-atualizar-resultado
      class="m-0 text-sm leading-6 basis-full text-n-slate-12"
      :class="{ 'mt-2': texto }"
    >
      {{ texto }}
    </p>
  </div>
</template>
