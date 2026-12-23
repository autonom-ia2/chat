<script setup>
import { computed } from 'vue';
import { useRoute } from 'vue-router';
import { useVersaoDaTela } from 'dashboard/components/autonomia/guide/telaGuardada';

defineProps({
  keepAlive: {
    type: Boolean,
    default: true,
  },
});

const route = useRoute();
const versaoDaTela = useVersaoDaTela();
// Sem versão nova, sem chave: a tela continua servindo a vários endereços.
const chaveDaTela = computed(() => {
  const versao = versaoDaTela(route.path);
  return versao ? `${route.path}|${versao}` : undefined;
});
</script>

<template>
  <div
    class="flex flex-col justify-between flex-1 h-full m-0 overflow-auto bg-n-surface-1"
  >
    <router-view v-slot="{ Component }">
      <keep-alive v-if="keepAlive">
        <component :is="Component" :key="chaveDaTela" />
      </keep-alive>
      <component :is="Component" v-else :key="chaveDaTela" />
    </router-view>
  </div>
</template>
