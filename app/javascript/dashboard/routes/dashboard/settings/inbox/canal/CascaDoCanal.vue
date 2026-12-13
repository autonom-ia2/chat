<script setup>
// #3776 — a moldura da tela do canal conectado, comum a todas as partes.
// Computador: o menu das partes sobe para o alto da coluna da esquerda, com o voltar em cima, e fica preso enquanto a
// parte rola (a coluna não fica mais vazia). O topo do canal e a parte ocupam a coluna da direita.
// Celular e tablet: o topo, um controle só para trocar de parte (TrocarDeParte) e a parte, que começa na primeira tela.
// A moldura não sabe quem pode mudar: o que trava quem só vê fica no conteúdo (slot padrão), como antes.
import { computed } from 'vue';
import { useRoute } from 'vue-router';
import MenuDasPartes from './MenuDasPartes.vue';
import TrocarDeParte from './TrocarDeParte.vue';

defineProps({
  partes: { type: Array, required: true },
  atual: { type: String, required: true },
  pontos: { type: Object, default: () => ({}) },
  destino: { type: Function, required: true },
});

const route = useRoute();
const listaDeCanais = computed(() => ({
  name: 'settings_inbox_list',
  params: { accountId: route.params.accountId },
}));
</script>

<template>
  <div
    class="w-full px-4 mx-auto max-w-7xl md:px-8 lg:grid lg:grid-cols-[16rem_minmax(0,1fr)] lg:gap-8 lg:items-start"
    data-casca-do-canal
  >
    <aside
      class="hidden lg:flex lg:flex-col lg:gap-3 lg:sticky lg:top-0"
      data-coluna-das-partes
    >
      <router-link
        :to="listaDeCanais"
        data-voltar-da-coluna
        class="inline-flex items-center self-start gap-2 px-1 -mx-1 text-sm font-semibold rounded-lg min-h-11 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      >
        <span
          class="i-lucide-arrow-left size-4 rtl:rotate-180"
          aria-hidden="true"
        />
        {{ $t('CANAIS_DE_ATENDIMENTO.TITULO') }}
      </router-link>
      <MenuDasPartes
        :partes="partes"
        :atual="atual"
        :pontos="pontos"
        :destino="destino"
      />
    </aside>
    <div class="flex flex-col min-w-0 gap-6">
      <slot name="topo" />
      <TrocarDeParte
        class="lg:hidden"
        :partes="partes"
        :atual="atual"
        :pontos="pontos"
        :destino="destino"
      />
      <slot />
    </div>
  </div>
</template>
