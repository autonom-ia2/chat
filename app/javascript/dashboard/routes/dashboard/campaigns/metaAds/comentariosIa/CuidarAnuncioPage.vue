<script setup>
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { frontendURL } from 'dashboard/helper/URLHelper';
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
const lida = ref(false);
const lerAnuncio = async () => {
  const asked = adId.value;
  gestao.value = null;
  lida.value = !isCloudFeatureEnabled(FEATURE_FLAGS.META_ADS_GESTAO);
  if (lida.value) return;
  const data = await lerGestao(asked);
  if (asked !== adId.value) return;
  gestao.value = data;
  lida.value = true;
};
watch(adId, lerAnuncio, { immediate: true });

// #4009: sem a gestão, o painel só mostra os comentários do anúncio que gastou no período (MetaAdsAdDetail), e daqui não dá para
// saber: a tela não promete "Responder no anúncio". Enquanto lê, `null`: nem promete, nem manda ao aplicativo.
const respostaCerta = computed(() =>
  lida.value ? Boolean(gestao.value) : null
);

const cabecalho = computed(() => {
  const text = gestao.value?.post?.message || gestao.value?.name;
  return text ? { image_url: null, text } : null;
});

const caixa = inboxId =>
  frontendURL(`accounts/${route.params.accountId}/inbox/${inboxId}`);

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
const voltar = () =>
  router.push(deAgentes.value ? paraAgentes() : paraOAnuncio());
// #4039: o anúncio abre na aba da rede certa, já no comentário que a pessoa tocou.
const responder = ({ id, network, responder: escrever }) => {
  const destino = paraOAnuncio();
  router.push({
    ...destino,
    query: {
      ...destino.query,
      comentario: id,
      rede: network,
      ...(escrever && { responder: '1' }),
    },
  });
};
</script>

<template>
  <section
    data-meta-ads-cuidar-tela
    class="flex h-full w-full min-w-0 flex-col overflow-y-auto bg-n-slate-2"
  >
    <div
      class="mx-auto flex w-full max-w-3xl flex-col gap-5 p-4 pb-24 sm:p-5 lg:p-8"
    >
      <CuidarComentarios
        :target="target"
        :post="cabecalho"
        origin="anuncio"
        :back-label="voltarLabel"
        :can-manage="canManage"
        :inbox-path-of="caixa"
        :resposta-certa="respostaCerta"
        @back="voltar"
        @reply="responder"
      />
    </div>
  </section>
</template>
