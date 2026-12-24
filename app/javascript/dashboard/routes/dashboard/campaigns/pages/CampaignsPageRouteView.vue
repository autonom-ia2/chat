<script setup>
import { computed, onMounted } from 'vue';
import { useRoute } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import { useContaMudou } from 'dashboard/components/autonomia/guide/contaMudou';
import { useVersaoDaTela } from 'dashboard/components/autonomia/guide/telaGuardada';

defineProps({
  keepAlive: { type: Boolean, default: true },
});

const store = useStore();
const route = useRoute();
const versaoDaTela = useVersaoDaTela();
// Sem versão nova, sem chave: a tela continua servindo a vários endereços.
const chaveDaTela = computed(() => {
  const versao = versaoDaTela(route.path);
  return versao ? `${route.path}|${versao}` : undefined;
});

onMounted(() => {
  store.dispatch('campaigns/get');
  store.dispatch('labels/get');
});
// A lista é lida aqui, não na tela de dentro: por isso ela também se refaz.
useContaMudou(['campaigns'], () => {
  store.dispatch('campaigns/get');
  return false;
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
