<script setup>
import { computed } from 'vue';
import { useLevarAteLa } from 'dashboard/composables/useLevarAteLa';
import { chaveDaTela } from './useNavegacaoDoGuia';
import Button from 'dashboard/components-next/button/Button.vue';

// #4083 — o que a tarefa longa começou e não se sabe se terminou: não é falha.
// Os nomes numa linha só e um botão por cliente, até onde a pessoa vê.
const props = defineProps({
  // Uma linha de `nao_feitos`: o texto (`motivo`) e as telas, escritos no servidor.
  linha: {
    type: Object,
    required: true,
  },
});

const { destino, levar } = useLevarAteLa();

const telas = computed(() =>
  (props.linha.telas || []).filter(nav =>
    destino(nav.route_name, nav.params, nav.query)
  )
);
const ver = nav =>
  levar({ rota: nav.route_name, params: nav.params, query: nav.query });
</script>

<template>
  <div class="flex flex-col gap-3">
    <p class="flex items-start gap-2 mb-0 text-sm break-words text-n-slate-12">
      <span
        class="i-lucide-circle-help size-4 shrink-0 mt-1 text-n-amber-11"
        aria-hidden="true"
      />
      <span class="min-w-0">{{ linha.motivo }}</span>
    </p>
    <div v-if="telas.length" class="flex flex-col items-start gap-3">
      <Button
        v-for="nav in telas"
        :key="chaveDaTela(nav)"
        :label="nav.botao"
        icon="i-lucide-arrow-right"
        trailing-icon
        blue
        faded
        class="max-w-full min-h-11 [&>span]:truncate"
        @click="ver(nav)"
      />
    </div>
  </div>
</template>
