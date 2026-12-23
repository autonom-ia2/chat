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

// Routes that read or clear their own query params opt out of
// query-keyed remounts, else every query change rebuilds the page.
const routeKey = computed(() => {
  const endereco = route.meta.reuseOnQueryChange ? route.path : route.fullPath;
  return `${endereco}|${versaoDaTela(route.path)}`;
});
</script>

<template>
  <div
    class="flex flex-col w-full h-full m-0 pb-8 pt-4 px-6 overflow-auto bg-n-surface-1"
  >
    <div class="flex items-start w-full max-w-5xl mx-auto">
      <router-view v-slot="{ Component }">
        <keep-alive v-if="keepAlive">
          <component :is="Component" :key="routeKey" />
        </keep-alive>
        <component :is="Component" v-else :key="routeKey" />
      </router-view>
    </div>
  </div>
</template>
