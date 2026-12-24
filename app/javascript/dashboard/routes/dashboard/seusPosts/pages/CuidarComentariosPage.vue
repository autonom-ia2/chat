<script setup>
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import ComentariosIaAPI from 'dashboard/api/comentariosIa';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import BotaoDoTopo from '../../campaigns/metaAds/comentariosIa/BotaoDoTopo.vue';
import CuidarComentarios from '../../campaigns/metaAds/comentariosIa/CuidarComentarios.vue';
import TopoDoCuidado from '../../campaigns/metaAds/comentariosIa/TopoDoCuidado.vue';
import { linkSeguro, redeDoPerfil } from '../seusPostsDados';

// Seus posts (#2212, B1): "Cuidar dos comentários" de um post. A tela é a do #2212 (CuidarComentarios), a mesma do
// anúncio (B2); esta página só a coloca no endereço do post, lê o post (foto, legenda, caixa e `can_manage`, o mesmo
// do F2) e volta para ele. O cuidado em si vem de GET seus_posts/posts/:post_id/cuidado.
// #2520: o post vem do próprio cuidado (GET .../cuidado/post), com a régua dele. Sem seus_posts_comentarios não há o post
// por dentro: o "Voltar" vai para a lista do Seus posts, e "Responder" abre a rede (#4059).
const route = useRoute();
const router = useRouter();

const perfilId = computed(() => route.query.perfil);
const postId = computed(() => route.params.postId);
const target = computed(() => ({
  kind: 'post',
  id: postId.value,
  perfil: perfilId.value,
}));

const KEY = 'META_ADS_COMMENTS_AI.SCREEN';
const FILA = 'META_ADS_COMMENTS_AI.FILA';
const dados = ref(null);
// 'acesso' (403) ou 'rede' (o resto). A tela de cuidar só abre com o post lido: sem ele não há `can_manage`, e quem
// pode mudar veria só leitura, sem explicação. Falhou, a tela diz e oferece tentar de novo.
const erro = ref(null);
// Trocar de post no meio de uma leitura: só a resposta da leitura mais nova vale.
let leitura = 0;
const lerPost = async () => {
  leitura += 1;
  const minha = leitura;
  dados.value = null;
  erro.value = null;
  try {
    const { data } = await ComentariosIaAPI.getPostDoCuidado(target.value);
    if (minha === leitura) dados.value = data;
  } catch (error) {
    if (minha === leitura)
      erro.value = error?.response?.status === 403 ? 'acesso' : 'rede';
  }
};
watch(() => [perfilId.value, postId.value], lerPost, { immediate: true });

const cabecalho = computed(() =>
  dados.value?.post
    ? {
        image_url: dados.value.post.image_url,
        text: dados.value.post.text,
        network: dados.value.perfil?.network,
        link: linkSeguro(dados.value.post.permalink),
      }
    : null
);
// Antes de o post chegar, o topo já mostra a rede certa.
const redeAntesDeLer = computed(() => ({
  network: redeDoPerfil(perfilId.value),
}));
// A caixa do perfil, para o aviso de conexão que caiu reconectar a mesma: "Conectar o Instagram" (#3492) entra e volta para este
// post; "Conectar o Facebook" (#4010) entra aqui mesmo.
const caixaDa = rede =>
  dados.value?.perfil?.network === rede
    ? dados.value.perfil.inbox_id || null
    : null;
const caixaDoInstagram = computed(() => caixaDa('instagram'));
const caixaDoFacebook = computed(() => caixaDa('facebook'));

const { isCloudFeatureEnabled } = useAccount();
const comPostPorDentro = computed(() =>
  isCloudFeatureEnabled(FEATURE_FLAGS.SEUS_POSTS_COMENTARIOS)
);
// #2479: aberto pelo "Criar agente" de Agentes (?de=agentes), volta para Agentes.
const { t } = useI18n();
const deAgentes = computed(() => route.query.de === 'agentes');
// #4010: "Alterar" na página do agente (?vende=) abre o que ele vende e volta para ela.
const doAgente = computed(() => route.query.vende);
const voltarLabel = computed(() =>
  deAgentes.value
    ? t('AGENTS.AGENTE_DO_POST.CRIAR.VOLTAR_AGENTES')
    : t(`${KEY}.${comPostPorDentro.value ? 'BACK_POST' : 'BACK_POSTS'}`)
);
const paraOPost = () => ({
  name: 'seus_posts_post',
  params: { accountId: route.params.accountId, postId: postId.value },
  query: { perfil: perfilId.value, dias: route.query.dias },
});
const paraAgentes = () => ({
  name: 'autonomia_agents_index',
  params: { accountId: route.params.accountId },
});
const paraALista = () => ({
  name: 'seus_posts_index',
  params: { accountId: route.params.accountId },
  query: { perfil: perfilId.value, dias: route.query.dias },
});
const voltar = () => {
  if (doAgente.value)
    router.push({
      name: 'autonomia_agent_panel',
      params: {
        accountId: route.params.accountId,
        agentId: doAgente.value,
      },
    });
  else if (deAgentes.value) router.push(paraAgentes());
  else router.push(comPostPorDentro.value ? paraOPost() : paraALista());
};
</script>

<template>
  <section
    data-seus-posts-cuidar-tela
    class="flex h-full w-full min-w-0 flex-col overflow-y-auto bg-n-slate-2"
  >
    <div
      class="mx-auto flex w-full max-w-5xl flex-col gap-4 px-4 pb-24 pt-2 md:gap-6 md:px-8 md:pb-8 md:pt-6"
    >
      <template v-if="!dados">
        <button
          type="button"
          data-seus-posts-cuidar-voltar
          class="inline-flex min-h-11 items-center gap-2 self-start rounded-lg border-0 bg-transparent px-1 text-sm font-medium text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="voltar"
        >
          <span class="i-lucide-arrow-left size-4" aria-hidden="true" />
          {{ voltarLabel }}
        </button>
        <TopoDoCuidado
          v-if="erro"
          data-seus-posts-cuidar-erro
          role="alert"
          :frase="
            $t(
              erro === 'acesso'
                ? `${KEY}.NO_ACCESS`
                : `${FILA}.NAO_ABRIU.TITULO`
            )
          "
          :apoio="erro === 'acesso' ? '' : $t(`${KEY}.ERROR`)"
          :post="redeAntesDeLer"
        >
          <template v-if="erro !== 'acesso'" #default>
            <BotaoDoTopo
              data-seus-posts-cuidar-de-novo
              :texto="$t(`${KEY}.RETRY`)"
              icone="i-lucide-refresh-cw"
              @click="lerPost"
            />
          </template>
        </TopoDoCuidado>
        <div v-else data-seus-posts-cuidar-lendo role="status" aria-busy="true">
          <TopoDoCuidado :frase="$t(`${FILA}.ABRINDO`)" :post="redeAntesDeLer">
            <div
              class="h-36 rounded-2xl bg-white/[0.06] motion-safe:animate-pulse sm:h-28"
              aria-hidden="true"
            />
          </TopoDoCuidado>
        </div>
      </template>
      <CuidarComentarios
        v-else
        :target="target"
        :post="cabecalho"
        origin="post"
        :back-label="deAgentes || !comPostPorDentro ? voltarLabel : ''"
        :can-manage="Boolean(dados.can_manage)"
        :instagram-inbox-id="caixaDoInstagram"
        :facebook-inbox-id="caixaDoFacebook"
        :redes-que-respondem="comPostPorDentro ? undefined : []"
        @back="voltar"
      />
    </div>
  </section>
</template>
