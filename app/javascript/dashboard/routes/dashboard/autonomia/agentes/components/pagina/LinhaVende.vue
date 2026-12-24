<script setup>
import { computed, ref, useId, watch } from 'vue';
import { useRouter } from 'vue-router';
import VendasNoDirectAPI from 'dashboard/api/vendasNoDirect';
import { useAccount } from 'dashboard/composables/useAccount';
import AgenteBotao from '../AgenteBotao.vue';

// #4010 — "O que Ana vende", no resumo da página do agente. O texto mora em cada post ou anúncio; aqui ele só aparece quando ela vende em
// algum. Um: "Alterar" abre o campo daquele post e volta para cá. Vários: o mais recente, quantos mais, e "Ver os posts".
const props = defineProps({
  agenteId: { type: [Number, String], required: true },
  nome: { type: String, required: true },
});

const NS = 'META_ADS_COMMENTS_AI.VENDA.PAGINA';
const tituloId = `vende-${useId()}`;
const router = useRouter();
const { accountScopedRoute } = useAccount();
const vendas = ref([]);
watch(
  () => props.agenteId,
  async id => {
    vendas.value = [];
    try {
      const { data } = await VendasNoDirectAPI.getVendasDoAgente(id);
      if (id === props.agenteId) vendas.value = data.sales;
    } catch {
      // Sem a leitura, a linha não aparece: ela é só um atalho.
    }
  },
  { immediate: true }
);
const primeira = computed(() => vendas.value[0]);
const mais = computed(() => vendas.value.length - 1);
const comBotao = computed(() => mais.value > 0 || primeira.value.can_change);

const alterar = () => {
  const { kind, target_id: id, perfil } = primeira.value;
  const vende = props.agenteId;
  router.push(
    kind === 'ad'
      ? accountScopedRoute('campaigns_meta_ads_cuidar', { adId: id }, { vende })
      : accountScopedRoute(
          'seus_posts_cuidar',
          { postId: id },
          { perfil, vende }
        )
  );
};
const verOsPosts = () => {
  const post = vendas.value.find(({ kind }) => kind === 'post');
  router.push(
    post
      ? accountScopedRoute(
          'seus_posts_index',
          {},
          { perfil: post.perfil, dias: '90', vendem: '1' }
        )
      : accountScopedRoute('campaigns_meta_ads_index')
  );
};
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <div
    v-if="primeira"
    data-linha="vende"
    role="group"
    :aria-labelledby="tituloId"
    class="flex flex-col gap-3 p-5 sm:flex-row sm:items-start"
  >
    <div class="flex items-start flex-1 min-w-0 gap-3">
      <span
        class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
        aria-hidden="true"
      >
        <span class="i-lucide-shopping-bag size-5 text-n-slate-11" />
      </span>
      <div class="flex flex-col flex-1 min-w-0 gap-1">
        <h3 :id="tituloId" class="m-0 text-sm font-semibold text-n-slate-11">
          {{ $t(`${NS}.TITULO`, { nome }) }}
        </h3>
        <p class="flex min-w-0 m-0 text-sm text-n-slate-12">
          <span class="truncate">{{ primeira.text }}</span>
          <span v-if="mais" class="ms-1 shrink-0">
            {{ $t(`${NS}.MAIS`, { count: mais }) }}
          </span>
        </p>
      </div>
    </div>
    <AgenteBotao
      v-if="comBotao"
      class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
      variante="fantasma"
      @click="mais ? verOsPosts() : alterar()"
    >
      {{ $t(`${NS}.${mais ? 'VER_POSTS' : 'ALTERAR'}`) }}
    </AgenteBotao>
  </div>
</template>
