<script setup>
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { lerGestao } from '../gestaoDoAnuncio';
import CuidarComentarios from './CuidarComentarios.vue';

// Anúncios da Meta (#2212, B2): "Cuidar dos comentários" de um anúncio. A tela é a mesma do post do Seus posts (B1,
// CuidarComentarios); esta página só a coloca no endereço do anúncio, lê o nome e o post dele (a gestão, #2161) para
// o cabeçalho e volta para o anúncio (?anuncio= no painel). O cuidado em si vem de GET
// meta_ads_connection/ads/:ad_id/cuidado, que diz as redes e a caixa. Mudar pede meta_ads_manage.
const route = useRoute();
const router = useRouter();

const adId = computed(() => String(route.params.adId));
const target = computed(() => ({ kind: 'ad', id: adId.value }));
const canManage = usePermissionGranted('meta_ads_manage');

// Sem a gestão (falhou a leitura, ou a flag meta_ads_gestao desligada: #2520, a tela abre sem ela), a tela de cuidar
// segue sem o cabeçalho do post. Sem a flag, nem pergunta (o servidor responderia 404).
const { isCloudFeatureEnabled } = useAccount();
const gestao = ref(null);
const lerAnuncio = async () => {
  const asked = adId.value;
  gestao.value = null;
  if (!isCloudFeatureEnabled(FEATURE_FLAGS.META_ADS_GESTAO)) return;
  const data = await lerGestao(asked);
  if (asked === adId.value) gestao.value = data;
};
watch(adId, lerAnuncio, { immediate: true });

const cabecalho = computed(() => {
  const text = gestao.value?.post?.message || gestao.value?.name;
  return text ? { image_url: null, text } : null;
});

// #4059: a rede cuja flag dos comentários está ligada responde daqui; nas outras, "Responder" abre a rede.
const redesQueRespondem = computed(() =>
  [
    ['instagram', FEATURE_FLAGS.META_ADS_COMENTARIOS_INSTAGRAM],
    ['facebook', FEATURE_FLAGS.META_ADS_COMENTARIOS_FACEBOOK],
  ]
    .filter(([, flag]) => isCloudFeatureEnabled(flag))
    .map(([rede]) => rede)
);

// #2479: aberto pelo "Criar agente" de Agentes (?de=agentes), volta para Agentes.
const { t } = useI18n();
const deAgentes = computed(() => route.query.de === 'agentes');
const voltarLabel = computed(() =>
  deAgentes.value ? t('AGENTS.AGENTE_DO_POST.CRIAR.VOLTAR_AGENTES') : ''
);
const paraOAnuncio = () => ({
  name: 'campaigns_meta_ads_index',
  params: { accountId: route.params.accountId },
  query: { aba: 'resultado', anuncio: adId.value },
});
const paraAgentes = () => ({
  name: 'autonomia_agents_index',
  params: { accountId: route.params.accountId },
});
// #4010: "Alterar" na página do agente (?vende=) abre o que ele vende e volta para ela.
const paraOAgente = () => ({
  name: 'autonomia_agent_panel',
  params: { accountId: route.params.accountId, agentId: route.query.vende },
});
const voltar = () => {
  if (route.query.vende) router.push(paraOAgente());
  else router.push(deAgentes.value ? paraAgentes() : paraOAnuncio());
};
</script>

<template>
  <section
    data-meta-ads-cuidar-tela
    class="flex h-full w-full min-w-0 flex-col overflow-y-auto bg-n-slate-2"
  >
    <div
      class="mx-auto flex w-full max-w-5xl flex-col gap-4 px-4 pb-24 pt-2 md:gap-6 md:px-8 md:pb-8 md:pt-6"
    >
      <CuidarComentarios
        :target="target"
        :post="cabecalho"
        origin="anuncio"
        :back-label="voltarLabel"
        :can-manage="canManage"
        :redes-que-respondem="redesQueRespondem"
        @back="voltar"
      />
    </div>
  </section>
</template>
