<script setup>
// #3776 — a moldura da tela do canal conectado, comum a todas as partes.
// Computador: o menu das partes sobe para o alto da coluna da esquerda, com o voltar em cima, e fica preso enquanto a
// parte rola (a coluna não fica mais vazia). O topo do canal e a parte ocupam a coluna da direita.
// Celular e tablet: o topo, um controle só para trocar de parte (TrocarDeParte) e a parte, que começa na primeira tela.
// Na Visão geral, os cartões das partes fazem esse papel (no computador, quem faz é o menu preso).
// A moldura não sabe quem pode mudar: o que trava quem só vê fica no conteúdo (slot padrão), como antes.
import { computed } from 'vue';
import { useRoute } from 'vue-router';
import MenuDasPartes from './MenuDasPartes.vue';
import TrocarDeParte from './TrocarDeParte.vue';
import { VISAO_GERAL } from './partesDoCanal';
import { useVoltaDeQuemVeioDoAgente } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useVoltaAoAgente';

defineProps({
  partes: { type: Array, required: true },
  atual: { type: String, required: true },
  pontos: { type: Object, default: () => ({}) },
  destino: { type: Function, required: true },
  // Quem só vê e não resolve o problema do canal: o menu diz o estado, não "Precisa de você".
  soVer: { type: Boolean, default: false },
});

const route = useRoute();
// #4147: quem veio do agente para o canal voltar a funcionar volta a ele por aqui.
const voltaAoAgente = useVoltaDeQuemVeioDoAgente();
const listaDeCanais = computed(
  () =>
    voltaAoAgente?.rota ?? {
      name: 'settings_inbox_list',
      params: { accountId: route.params.accountId },
    }
);
</script>

<template>
  <div
    class="w-full px-4 mx-auto max-w-7xl md:px-8 lg:grid lg:grid-cols-[17rem_minmax(0,1fr)] lg:gap-8 lg:items-start"
    data-casca-do-canal
  >
    <!-- #3850: nas partes, o voltar fica numa linha da altura da faixa do topo (lg:min-h-20) e o menu desce o mesmo
         espaço que a parte (gap-6): o cartão do menu começa na mesma linha do que vem logo abaixo da faixa. -->
    <aside
      class="hidden lg:flex lg:flex-col lg:sticky lg:top-0"
      :class="atual === VISAO_GERAL ? 'lg:gap-3' : 'lg:gap-6'"
      data-coluna-das-partes
    >
      <!-- A altura fica no invólucro: o link (área de toque e contorno do foco) continua do tamanho da linha. -->
      <div
        class="flex items-center"
        :class="{ 'lg:min-h-20': atual !== VISAO_GERAL }"
      >
        <router-link
          :to="listaDeCanais"
          data-voltar-da-coluna
          class="inline-flex items-center gap-2 px-1 -mx-1 text-sm font-semibold rounded-lg min-h-11 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        >
          <span
            class="i-lucide-arrow-left size-4 rtl:rotate-180"
            aria-hidden="true"
          />
          {{ voltaAoAgente?.rotulo ?? $t('CANAIS_DE_ATENDIMENTO.TITULO') }}
        </router-link>
      </div>
      <MenuDasPartes
        :partes="partes"
        :atual="atual"
        :pontos="pontos"
        :destino="destino"
        :so-ver="soVer"
      />
    </aside>
    <div class="flex flex-col min-w-0 gap-6">
      <slot name="topo" />
      <!-- Na Visão geral, os cartões das partes já são o menu: o TrocarDeParte não repete a mesma lista. -->
      <TrocarDeParte
        v-if="atual !== VISAO_GERAL"
        class="lg:hidden"
        :partes="partes"
        :atual="atual"
        :pontos="pontos"
        :destino="destino"
        :so-ver="soVer"
      />
      <slot />
    </div>
  </div>
</template>
