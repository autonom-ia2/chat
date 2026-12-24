<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { frontendURL } from 'dashboard/helper/URLHelper';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import SeusPostsAPI from 'dashboard/api/seusPosts';
import ComentariosIaAPI from 'dashboard/api/comentariosIa';
import CuidandoFaixa from 'dashboard/routes/dashboard/campaigns/metaAds/comentariosIa/CuidandoFaixa.vue';
import FaltaLiberarInstagram from 'dashboard/routes/dashboard/campaigns/metaAds/comentariosIa/FaltaLiberarInstagram.vue';
import { useVoltaDoInstagram } from 'dashboard/routes/dashboard/campaigns/metaAds/comentariosIa/useVoltaDoInstagram';
import Button from 'dashboard/components-next/button/Button.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import AtualizarPosts from '../components/AtualizarPosts.vue';
import EsperandoVoce from '../components/EsperandoVoce.vue';
import EstadoVazio from '../components/EstadoVazio.vue';
import FaixaDaVenda from '../components/FaixaDaVenda.vue';
import NumeroQuadro from '../components/NumeroQuadro.vue';
import PostCard from '../components/PostCard.vue';
import { flagsDoCuidado, perfilParaTela } from '../seusPostsDados';
import { useAtualizarPosts } from '../useAtualizarPosts';
import { useLiberarAcesso } from '../useLiberarAcesso';
import {
  ICONE_DA_REDE,
  PERIODOS,
  PERIODO_PADRAO,
  comparacao,
  comparacaoCurta,
  formatar,
  legendaDoAnuncio,
  vereditoDoPost,
} from '../seusPostsHelpers';

// Seus posts (#2302, F1 #2304): página própria em Crescer. Usa as caixas do Instagram e da Página do Facebook, sem
// conexão própria. De cima para baixo: perfil e período, a frase do período, os números e a grade dos posts do
// período. Uma ação principal: abrir um post. Com os comentários (F2, #2305, flag seus_posts_comentarios), cada
// cartão diz quantos comentários esperam você e abre o post aqui dentro; uma faixa e um filtro levam aos posts com
// gente esperando. Com o cuidado da IA (#2212, flag meta_ads_comentarios_ia), o selo "Cuidando" em cada cartão e a
// faixa "Cuidando dos comentários de N posts", com "Pausar todos".
//
// Quem acabou de publicar acha o post na hora (#3317): a tela procura os novos sozinha, e tem o botão Atualizar
// (useAtualizarPosts).
//
// Com a venda (#4010, flag meta_ads_venda_na_conversa), quem precisa de você sobe para o alto, de qualquer post (FaixaDaVenda), e o período
// vira uma escolha só.
//
// Os dados vêm de GET seus_posts (SeusPosts::Leitura). Perfil e período ficam no endereço (?perfil=, ?dias=).
const { t, locale } = useI18n();
const route = useRoute();
const router = useRouter();

const dias = computed(() => {
  const valor = Number(route.query.dias);
  return PERIODOS.includes(valor) ? valor : PERIODO_PADRAO;
});
const mudarQuery = query =>
  router.replace({ query: { ...route.query, ...query } });
const escolherDias = valor => mudarQuery({ dias: String(valor) });
const opcoesDePeriodo = computed(() =>
  PERIODOS.map(valor => ({
    value: valor,
    label: t('META_ADS_COMMENTS_AI.VENDA.FAIXA.PERIODO', { days: valor }),
  }))
);

const dados = ref(null);
const carregando = ref(true);
// 'rede' (falha de rede ou do servidor, com "Tentar de novo") ou 'acesso' (403: a função não abre Seus posts).
const erro = ref(null);
const { atualizando, resultado, esquecer, atualizar, procurarSozinha } =
  useAtualizarPosts({ dados, days: dias });
// Trocar 7 → 90 dias rápido: só a última leitura pedida vale.
let ultimoPedido = 0;
const carregar = async () => {
  ultimoPedido += 1;
  const pedido = ultimoPedido;
  carregando.value = true;
  erro.value = null;
  esquecer();
  try {
    const { data } = await SeusPostsAPI.get({
      perfil: route.query.perfil || undefined,
      days: dias.value,
    });
    if (pedido !== ultimoPedido) return;
    // #4093: o link da equipe sem o perfil é de um Instagram. Se o primeiro perfil é uma Página, abre o primeiro Instagram.
    const doInstagram = data.perfis.find(item => item.network === 'instagram');
    if (
      route.query.liberou &&
      !route.query.perfil &&
      doInstagram &&
      data.perfil.network !== 'instagram'
    ) {
      mudarQuery({ perfil: doInstagram.id });
      return;
    }
    dados.value = data;
    procurarSozinha();
  } catch (error) {
    if (pedido !== ultimoPedido) return;
    const status = error?.response?.status;
    // Perfil do endereço que não é mais da conta: volta para o primeiro perfil.
    if (status === 404 && route.query.perfil) {
      mudarQuery({ perfil: undefined, liberou: undefined });
      return;
    }
    erro.value = status === 403 ? 'acesso' : 'rede';
  } finally {
    if (pedido === ultimoPedido) carregando.value = false;
  }
};
watch(() => [route.query.perfil, dias.value], carregar, { immediate: true });

const nomes = computed(() =>
  Object.fromEntries(
    (dados.value?.perfis || []).map(item => [item.id, item.name])
  )
);
const perfil = computed(() => {
  const lido = dados.value?.perfil;
  return lido ? perfilParaTela(lido, nomes.value[lido.id]) : null;
});
const perfis = computed(() => dados.value?.perfis || []);
const perfilId = computed({
  get: () => perfil.value?.id || '',
  // O link da equipe (`liberou`, #4093) vale para o Instagram que ela liberou, não para o próximo que a pessoa escolher.
  set: valor => mudarQuery({ perfil: valor, liberou: undefined }),
});

// Perfil ainda não lido vai sem nome: a escolha diz a rede.
const nomeDoPerfil = item =>
  item.name
    ? t(`SEUS_POSTS.PROFILE.${item.network}`, { name: item.name })
    : t(`SEUS_POSTS.PROFILE_NO_NAME.${item.network}`);
const opcoesDePerfil = computed(() =>
  perfis.value.map(item => ({ value: item.id, label: nomeDoPerfil(item) }))
);
const tituloDoPerfil = computed(() =>
  perfil.value
    ? nomeDoPerfil({ network: perfil.value.rede, name: perfil.value.nome })
    : ''
);

const resumo = computed(() => perfil.value?.resumo);
// Abaixo disso o Instagram não manda quem começou a seguir.
const MIN_SEGUIDORES = 100;
const num = valor => formatar(valor, locale.value);
// Seguidores novos do período. A Meta manda quem começou a seguir (Instagram: follows_and_unfollows no lado FOLLOWER;
// Página: page_daily_follows_unique), não o saldo; negativo só por erro, e mesmo assim não vira "-3 começaram".
const mudancaDeSeguidores = novos => {
  if (novos === null) return null;
  if (novos < 0)
    return {
      texto: t('SEUS_POSTS.TILES.FOLLOWERS.LEFT', { count: num(-novos) }),
      tom: 'desce',
    };
  return {
    texto: t('SEUS_POSTS.TILES.FOLLOWERS.NEW', { count: num(novos) }),
    tom: novos > 0 ? 'sobe' : 'igual',
  };
};

const manchete = computed(() => {
  // Sem as vezes (a Meta não mandou) não é "não apareceram": isso só com zero de verdade.
  if (resumo.value?.apareceu === null)
    return t('SEUS_POSTS.HEADLINE.NO_NUMBER', { days: dias.value });
  if (!resumo.value?.apareceu)
    return t('SEUS_POSTS.HEADLINE.ZERO', { days: dias.value });
  return t(`SEUS_POSTS.HEADLINE.${perfil.value.rede}`, {
    count: num(resumo.value.apareceu),
  });
});
const mudancaDaManchete = computed(() => {
  if (!resumo.value) return null;
  if (resumo.value.primeiroPeriodo)
    return { texto: t('SEUS_POSTS.CHANGE.FIRST_PERIOD'), tom: 'igual' };
  return comparacao(
    resumo.value.apareceu,
    resumo.value.apareceuAntes,
    dias.value,
    t,
    locale.value
  );
});

const quadros = computed(() => {
  const r = resumo.value;
  const muda = (atual, antes) => comparacaoCurta(atual, antes, t, locale.value);
  // Só com o total abaixo do mínimo: total que a Meta não mandou fica "—", sem o aviso.
  const poucosSeguidores =
    r.seguidoresNovos === null &&
    r.seguidores !== null &&
    r.seguidores < MIN_SEGUIDORES;
  return [
    {
      nome: 'people',
      label: t('SEUS_POSTS.TILES.PEOPLE.LABEL'),
      // No Instagram é o teto: a mesma pessoa pode contar num post e num story.
      // Sem o número, só "—" (nunca "até —").
      valor:
        r.pessoasAte && r.pessoas !== null
          ? t('SEUS_POSTS.TILES.PEOPLE.UP_TO', { count: num(r.pessoas) })
          : num(r.pessoas),
      mudanca: muda(r.pessoas, r.pessoasAntes),
      ajuda: t(`SEUS_POSTS.TILES.PEOPLE.HELP_${perfil.value.rede}`),
      anuncio: r.lados.pessoas,
    },
    {
      nome: 'interactions',
      label: t('SEUS_POSTS.TILES.INTERACTIONS.LABEL'),
      valor: num(r.interacoes),
      mudanca: muda(r.interacoes, r.interacoesAntes),
      ajuda: t(`SEUS_POSTS.TILES.INTERACTIONS.HELP_${perfil.value.rede}`),
      anuncio: r.lados.interacoes,
    },
    {
      nome: 'followers',
      label: t('SEUS_POSTS.TILES.FOLLOWERS.LABEL'),
      valor: num(r.seguidores),
      // Quem começou a seguir vai na linha da comparação. Abaixo de 100 seguidores o Instagram não conta: o quadro
      // diz isso no lugar.
      mudanca: mudancaDeSeguidores(r.seguidoresNovos),
      extra: poucosSeguidores
        ? t('SEUS_POSTS.TILES.FOLLOWERS.FEW', { min: MIN_SEGUIDORES })
        : '',
      anuncio: r.lados.seguidores,
    },
    // Mensagens só para quem vê a caixa (parecer da Funções): sem a contagem, o quadro não aparece.
    ...(r.mensagens === null
      ? []
      : [
          {
            nome: 'messages',
            label: t('SEUS_POSTS.TILES.MESSAGES.LABEL'),
            valor: num(r.mensagens),
            mudanca: muda(r.mensagens, r.mensagensAntes),
            ajuda: t('SEUS_POSTS.TILES.MESSAGES.HELP'),
            anuncio: false,
          },
        ]),
  ];
});
const legenda = computed(() =>
  legendaDoAnuncio(quadros.value, t, locale.value)
);
// "Vezes que apareceu" está no herói; a explicação dela fica junto das outras.
const ajudas = computed(() => [
  {
    nome: 'views',
    label: t('SEUS_POSTS.TILES.VIEWS.LABEL'),
    ajuda: t('SEUS_POSTS.TILES.VIEWS.HELP'),
  },
  ...quadros.value.filter(quadro => quadro.ajuda),
]);
const tituloDosNumeros = computed(() =>
  resumo.value?.comparado
    ? t('SEUS_POSTS.TILES.TITLE', { days: dias.value })
    : t('SEUS_POSTS.TILES.TITLE_NO_COMPARE', { days: dias.value })
);

// Os mais novos primeiro, e os que tiveram anúncio no fim (não competem com os outros).
const posts = computed(() =>
  [...(perfil.value?.posts || [])].sort(
    (a, b) =>
      Number(a.impulsionado) - Number(b.impulsionado) ||
      new Date(b.publicadoEm) - new Date(a.publicadoEm)
  )
);
// "Esperando você" (F2): só quando o servidor sabe contar (waiting_status ok). Os posts do período com alguém
// esperando, a soma deles para a faixa e o filtro da grade.
const comComentarios = computed(() => perfil.value?.esperandoStatus !== null);
const comEsperando = computed(() =>
  perfil.value?.esperandoStatus === 'ok'
    ? posts.value.filter(post => post.esperando)
    : []
);
const esperandoNoTotal = computed(() =>
  comEsperando.value.reduce((soma, post) => soma + post.esperando, 0)
);
const esperandoMais = computed(() =>
  comEsperando.value.some(post => post.esperandoMais)
);
const quemEspera = computed(() => ({
  pessoas: esperandoNoTotal.value,
  posts: comEsperando.value.length,
  ouMais: esperandoMais.value,
}));
const filtro = ref('all');
watch(perfilId, () => {
  filtro.value = 'all';
});
// Respondeu tudo e ninguém espera mais: volta para Todos, em vez de uma grade vazia.
watch(comEsperando, lista => {
  if (!lista.length) filtro.value = 'all';
});
// "Ver os posts", na página do agente (?vendem=1): os que vendem vêm primeiro.
const cuidados = ref([]);
const vendemPrimeiro = computed(() => {
  if (!route.query.vendem) return posts.value;
  const vendem = new Set(
    cuidados.value.filter(item => item.selling).map(item => item.post_id)
  );
  const vende = post => Number(vendem.has(String(post.id)));
  return [...posts.value].sort((a, b) => vende(b) - vende(a));
});
const postsVisiveis = computed(() =>
  filtro.value === 'waiting' ? comEsperando.value : vendemPrimeiro.value
);
const grade = ref(null);
const { isCloudFeatureEnabled } = useAccount();
const comVenda = computed(() =>
  isCloudFeatureEnabled(FEATURE_FLAGS.META_ADS_VENDA_NA_CONVERSA)
);
const verEsperando = () => {
  filtro.value = 'waiting';
  grade.value?.scrollIntoView({ behavior: 'smooth' });
};
// O cuidado da IA (#2212): os cuidados do perfil, lidos ao lado da página, sem travar. Falha vira lista vazia: o selo
// e a faixa são um atalho, a tela de cada post continua dizendo o estado.
// #2520: a flag do cuidado e a dos comentários da rede do perfil, como o servidor.
const comCuidado = computed(() =>
  Boolean(
    flagsDoCuidado(perfil.value?.rede)?.every(flag =>
      isCloudFeatureEnabled(flag)
    )
  )
);
const podeMudarCuidado = usePermissionGranted('posts_manage');
const mudandoTodos = ref(false);
const lerCuidados = async perfilLido => {
  cuidados.value = [];
  if (!comCuidado.value || !perfilLido) return;
  try {
    const { data } = await ComentariosIaAPI.getCuidados(perfilLido);
    if (perfil.value?.id === perfilLido) cuidados.value = data.cuidados;
  } catch {
    cuidados.value = [];
  }
};
watch(() => perfil.value?.id, lerCuidados, { immediate: true });
const cuidadoDe = post =>
  cuidados.value.find(item => item.post_id === String(post.id))?.care || null;
const postsCuidados = computed(() =>
  cuidados.value.map(item => {
    const post = (perfil.value?.posts || []).find(
      lido => String(lido.id) === item.post_id
    );
    return {
      id: item.post_id,
      status: item.care,
      network: item.network,
      modes: item.modes,
      results: item.results,
      image_url: post?.imagem || '',
      text: post?.legenda || t(`SEUS_POSTS.CARD.NO_TEXT.${perfil.value?.rede}`),
    };
  })
);
// Trocou de perfil enquanto pausava: a lista que voltou é do perfil anterior e não entra na faixa do novo.
const mudarTodos = async status => {
  const perfilMudado = perfil.value.id;
  mudandoTodos.value = true;
  try {
    const { data } = await ComentariosIaAPI.mudarTodos(perfilMudado, status);
    if (perfil.value?.id === perfilMudado) cuidados.value = data.cuidados;
  } catch {
    if (perfil.value?.id === perfilMudado)
      useAlert(t('META_ADS_COMMENTS_AI.BAND.ERROR'));
  } finally {
    mudandoTodos.value = false;
  }
};
const abrirCuidado = postId =>
  router.push({
    name: 'seus_posts_cuidar',
    params: { accountId: route.params.accountId, postId },
    query: { perfil: perfil.value.id },
  });

const linkDoPost = post =>
  comComentarios.value
    ? {
        name: 'seus_posts_post',
        params: { accountId: route.params.accountId, postId: post.id },
        query: { perfil: perfil.value.id, dias: route.query.dias },
      }
    : null;

// O destaque diz "Mais apareceu sem anúncio": só entra post que se sabe sem anúncio (boosted false). No Instagram
// (boosted nil, não se sabe) não há destaque.
const melhorPost = computed(
  () =>
    posts.value
      .filter(
        post => post.apareceu && !post.semInsights && !post.podeTerAnuncio
      )
      .sort((a, b) => b.apareceu - a.apareceu)[0]
);
// Como cada post foi contra o normal do perfil, em palavras, no cartão.
const vereditoDe = post => {
  const { nivel, vezes } = vereditoDoPost(post, perfil.value.media);
  if (['NO_INSIGHTS', 'NEW', 'NO_NORMAL'].includes(nivel)) return null;
  if (nivel === 'BOOSTED')
    return { nivel, texto: t('SEUS_POSTS.CARD.HAD_ADS') };
  return { nivel, texto: t(`SEUS_POSTS.VS_NORMAL.${nivel}`, { times: vezes }) };
};

// "Ver conversas" (#2209): a caixa abre com as conversas que começaram no período do cartão (?desde_dias=), em
// "Todas" e em todos os status, para a lista bater com "N pessoas mandaram mensagem".
const verConversas = computed(
  () => resumo.value?.mensagens !== null && perfil.value?.inboxId
);
const abrirConversas = () =>
  router.push({
    path: frontendURL(
      `accounts/${route.params.accountId}/inbox/${perfil.value.inboxId}`
    ),
    query: { desde_dias: String(dias.value) },
  });
const abrirNaRede = () => window.open(perfil.value.link, '_blank', 'noopener');

// Sem caixa: a criação da caixa de sempre (inbox_manage). Caixa sem a permissão: reautoriza a mesma caixa
// (useLiberarAcesso).
const podeCriarCaixa = usePermissionGranted('inbox_manage');
// Sem a permissão dos números: o perfil todo, ou só a leitura dos posts (os números do perfil ficam). Sem a dos
// comentários (F2): os números ficam, e a faixa pede para liberar (na Página; no Instagram, FaltaLiberarInstagram).
const semPermissao = computed(
  () =>
    perfil.value?.status === 'needs_permission' ||
    perfil.value?.postsStatus === 'needs_permission' ||
    perfil.value?.esperandoStatus === 'needs_permission'
);
const conectar = canal =>
  router.push(
    frontendURL(
      `accounts/${route.params.accountId}/settings/inboxes/new/${canal}`
    )
  );
const { podeLiberar, liberar } = useLiberarAcesso({
  perfil,
  precisa: semPermissao,
  reler: carregar,
});

// #4093: no Instagram, o aviso dos comentários fica no alto e diz o passo certo: pedir a liberação ou entrar. Com o login
// vencido nada se lê, nem os números: o aviso toma o lugar da página. E quem já entrou, ou recebeu o link da equipe, não
// volta para o "Libere os números": entrar de novo não traria o que a Meta não concedeu.
const VOLTA_DO_LOGIN = { purpose: 'seus_posts_comentarios' };
const { conexao, liberou } = useVoltaDoInstagram(() => route.query.perfil);
const noInstagram = computed(
  () =>
    perfil.value?.rede === 'instagram' &&
    isCloudFeatureEnabled(FEATURE_FLAGS.SEUS_POSTS_COMENTARIOS)
);
const faltaLiberar = computed(() => {
  if (erro.value || !noInstagram.value) return false;
  if (perfil.value.esperandoStatus === 'needs_permission') return true;
  return (
    [perfil.value.status, perfil.value.postsStatus].includes(
      'needs_permission'
    ) &&
    (perfil.value.motivo === 'login' || Boolean(conexao.value) || liberou.value)
  );
});
const acabouDeLiberar = computed(
  () =>
    !erro.value &&
    noInstagram.value &&
    perfil.value.esperandoStatus === 'ok' &&
    (conexao.value === 'ok' || liberou.value)
);
const caixaPorId = useMapGetter('inboxes/getInbox');
const avisoDeLiberou = computed(() => {
  const nome = caixaPorId.value(perfil.value.inboxId)?.provider_name;
  const chave = 'META_ADS_COMMENTS_AI.SCREEN.FALTA_LIBERAR.LIBEROU';
  return nome ? t(chave, { perfil: nome }) : t(`${chave}_SEM_PERFIL`);
});
</script>

<template>
  <section
    data-seus-posts
    class="flex h-full w-full min-w-0 flex-col overflow-y-auto bg-n-slate-2"
  >
    <div
      class="mx-auto flex w-full max-w-[90rem] flex-col p-4 pb-24 sm:p-5 lg:p-8"
      :class="comVenda ? 'gap-4 lg:gap-6' : 'gap-5'"
    >
      <header class="flex flex-col gap-1">
        <h1
          class="m-0 font-interDisplay text-[1.875rem] font-520 leading-tight tracking-[-0.02em] text-n-slate-12"
        >
          {{ $t('SEUS_POSTS.TITLE') }}
        </h1>
        <p class="m-0 text-sm leading-6 text-n-slate-11">
          {{ $t('SEUS_POSTS.SUBTITLE') }}
        </p>
      </header>

      <!-- #4093: os comentários do Instagram ainda não chegam, ou acabaram de chegar. Logo abaixo do título. -->
      <FaltaLiberarInstagram
        v-if="faltaLiberar"
        :key="perfil.id"
        :caixa-id="perfil.inboxId"
        :motivo="perfil.motivo || undefined"
        :volta="VOLTA_DO_LOGIN"
        :conexao="conexao"
        :liberou="liberou"
      />
      <p
        v-else-if="acabouDeLiberar"
        data-seus-posts-liberou
        role="status"
        class="m-0 flex items-center gap-2 rounded-2xl bg-n-teal-3 px-4 py-3 text-base font-medium text-n-slate-12 md:px-6"
      >
        <span
          class="i-lucide-circle-check size-5 shrink-0 text-n-teal-11"
          aria-hidden="true"
        />
        {{ avisoDeLiberou }}
      </p>
      <!-- #4010: quem precisa de você, mesmo com a Meta fora do ar ou outro perfil e período na tela. -->
      <FaixaDaVenda
        v-if="comVenda && erro !== 'acesso'"
        :no-comentario="filtro === 'waiting' ? 0 : esperandoNoTotal"
        :ou-mais="esperandoMais"
        @ver-comentarios="verEsperando"
      />
      <EsperandoVoce
        v-else-if="acabouDeLiberar && esperandoNoTotal"
        v-bind="quemEspera"
        :vendo="filtro === 'waiting'"
        @ver="verEsperando"
      />

      <div
        v-if="carregando && !dados"
        data-seus-posts-carregando
        class="flex flex-col gap-5"
        aria-busy="true"
        :aria-label="$t('SEUS_POSTS.LOADING')"
      >
        <div class="h-40 animate-pulse rounded-2xl bg-n-alpha-2" />
        <div class="grid grid-cols-2 gap-3 sm:grid-cols-4">
          <div
            v-for="quadro in 4"
            :key="quadro"
            class="h-24 animate-pulse rounded-xl bg-n-alpha-2"
          />
        </div>
      </div>

      <!-- 403: a função da pessoa não abre Seus posts. Não é erro de rede: não há o que tentar de novo. -->
      <EstadoVazio
        v-else-if="erro === 'acesso'"
        data-seus-posts-sem-acesso
        icon="i-lucide-lock-keyhole"
        :titulo="$t('SEUS_POSTS.NO_ACCESS.TITLE')"
        :texto="$t('SEUS_POSTS.NO_ACCESS.TEXT')"
      />

      <EstadoVazio
        v-else-if="erro"
        data-seus-posts-erro
        role="alert"
        icon="i-lucide-cloud-off"
        :titulo="$t('SEUS_POSTS.ERROR.TITLE')"
        :texto="$t('SEUS_POSTS.ERROR.TEXT')"
        :botao="$t('SEUS_POSTS.ERROR.RETRY')"
        botao-icon="i-lucide-refresh-cw"
        @acao="carregar"
      />

      <!-- Sem caixa do Instagram nem da Página: 1 frase, 1 botão e o link da Página. -->
      <EstadoVazio
        v-else-if="!perfil"
        data-seus-posts-sem-caixa
        icon="i-ri-instagram-line"
        :titulo="$t('SEUS_POSTS.NO_INBOX.TITLE')"
        :texto="
          podeCriarCaixa
            ? $t('SEUS_POSTS.NO_INBOX.TEXT')
            : $t('SEUS_POSTS.NO_INBOX.ASK_ADMIN')
        "
        :botao="podeCriarCaixa ? $t('SEUS_POSTS.NO_INBOX.BUTTON') : ''"
        botao-icon="i-ri-instagram-line"
        @acao="conectar('instagram')"
      >
        <button
          v-if="podeCriarCaixa"
          type="button"
          class="min-h-11 self-start text-balance border-0 bg-transparent px-0 text-start text-sm font-medium text-n-blue-11 underline-offset-2 hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
          @click="conectar('facebook')"
        >
          {{ $t('SEUS_POSTS.NO_INBOX.PAGE') }}
        </button>
      </EstadoVazio>

      <template v-else>
        <!-- Altura fixa: sem o período (caixa sem permissão), o seletor não sobe. -->
        <div
          class="flex flex-col gap-3 sm:min-h-[3.25rem] sm:flex-row sm:items-start sm:justify-between"
          :class="{ 'opacity-60': carregando }"
        >
          <div
            class="flex min-w-0 flex-wrap items-center justify-between gap-x-3 sm:flex-1 sm:justify-start"
            :class="{ 'sm:pt-1': !comVenda }"
          >
            <div
              v-if="perfis.length > 1"
              class="min-w-0 flex-1 sm:flex-initial"
            >
              <ChoiceSelect
                v-model="perfilId"
                data-seus-posts-perfil
                :options="opcoesDePerfil"
                :aria-label="$t('SEUS_POSTS.PROFILE_LABEL')"
                class="w-full sm:w-auto [&_[role=combobox]]:h-11"
              />
            </div>
            <p
              v-else
              class="m-0 inline-flex min-h-11 min-w-0 flex-1 items-center gap-2 text-sm font-semibold text-n-slate-12 sm:flex-initial"
            >
              <span
                :class="ICONE_DA_REDE[perfil.rede]"
                class="size-5 shrink-0"
                aria-hidden="true"
              />
              <span class="min-w-0 break-words">{{ tituloDoPerfil }}</span>
            </p>
            <AtualizarPosts
              v-if="perfil.postsStatus === 'ok'"
              :atualizando="atualizando || carregando"
              :resultado="resultado"
              @atualizar="atualizar"
            />
          </div>
          <ChoiceSelect
            v-if="perfil.status === 'ok' && comVenda"
            :model-value="dias"
            data-seus-posts-periodo
            :options="opcoesDePeriodo"
            :aria-label="$t('SEUS_POSTS.PERIOD_LABEL')"
            class="w-full sm:w-44 [&_[role=combobox]]:h-11"
            @update:model-value="escolherDias"
          />
          <div
            v-else-if="perfil.status === 'ok'"
            role="group"
            :aria-label="$t('SEUS_POSTS.PERIOD_LABEL')"
            class="grid w-full grid-cols-3 gap-1 rounded-2xl bg-n-alpha-1 p-1 sm:flex sm:w-fit"
          >
            <button
              v-for="valor in PERIODOS"
              :key="valor"
              type="button"
              :aria-pressed="valor === dias"
              :data-seus-posts-dias="valor"
              class="min-h-11 whitespace-nowrap rounded-xl border-0 px-4 text-sm font-medium focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
              :class="
                valor === dias
                  ? 'bg-n-solid-1 text-n-slate-12 shadow-sm'
                  : 'bg-transparent text-n-slate-11 hover:text-n-slate-12'
              "
              @click="escolherDias(valor)"
            >
              {{ $t('SEUS_POSTS.PERIODS', { days: valor }) }}
            </button>
          </div>
        </div>

        <!-- Caixa sem a permissão de números: um login e a pessoa volta para cá. Quem não pode trocar a credencial
             da caixa recebe o que pedir, sem botão. -->
        <EstadoVazio
          v-if="perfil.status === 'needs_permission' && !faltaLiberar"
          data-seus-posts-sem-permissao
          icon="i-lucide-lock-keyhole"
          :titulo="$t(`SEUS_POSTS.NO_PERMISSION.${perfil.rede}`)"
          :texto="
            podeLiberar
              ? $t(`SEUS_POSTS.NO_PERMISSION.TEXT_${perfil.rede}`)
              : $t('SEUS_POSTS.NO_PERMISSION.ASK_ADMIN')
          "
          :botao="podeLiberar ? $t('SEUS_POSTS.NO_PERMISSION.BUTTON') : ''"
          botao-icon="i-lucide-key-round"
          @acao="liberar"
        />

        <!-- A Meta não respondeu neste perfil: os outros continuam na escolha de cima. -->
        <EstadoVazio
          v-else-if="perfil.status === 'unavailable'"
          data-seus-posts-indisponivel
          role="alert"
          icon="i-lucide-cloud-off"
          :titulo="$t('SEUS_POSTS.UNAVAILABLE.TITLE')"
          :texto="$t('SEUS_POSTS.UNAVAILABLE.TEXT')"
          :botao="$t('SEUS_POSTS.ERROR.RETRY')"
          botao-icon="i-lucide-refresh-cw"
          @acao="carregar"
        />

        <!-- Nenhum post no período: sem números zerados, só a frase e o botão. Posts que a Meta não mandou agora não
             são "você não postou": os números aparecem e a grade diz o que houve. -->
        <EstadoVazio
          v-else-if="!posts.length && perfil.postsStatus === 'ok'"
          data-seus-posts-sem-post
          icon="i-lucide-image-off"
          :titulo="$t('SEUS_POSTS.POSTS.EMPTY_PERIOD', { days: dias })"
          :texto="
            dias < 90
              ? $t('SEUS_POSTS.POSTS.EMPTY_PERIOD_TEXT')
              : $t(`SEUS_POSTS.POSTS.EMPTY_POST.${perfil.rede}`)
          "
          :botao="
            dias < 90 || perfil.link
              ? dias < 90
                ? $t('SEUS_POSTS.POSTS.SEE_90')
                : $t(`SEUS_POSTS.POST.OPEN.${perfil.rede}`)
              : ''
          "
          :botao-icon="dias < 90 ? '' : 'i-lucide-external-link'"
          @acao="dias < 90 ? escolherDias(90) : abrirNaRede()"
        />

        <template v-else-if="perfil.status === 'ok'">
          <!-- O mesmo herói do painel de Anúncios: período, a frase e a comparação. -->
          <div
            data-seus-posts-heroi
            class="relative flex flex-col gap-4 overflow-hidden rounded-2xl bg-n-heroi px-5 py-5 text-white ring-1 ring-inset ring-white/10 transition-opacity dark:bg-n-heroi-escuro sm:px-7 sm:py-6"
            :class="{ 'opacity-60': carregando }"
          >
            <span
              aria-hidden="true"
              class="pointer-events-none absolute -end-16 -top-24 size-72 rounded-full border-[3rem] border-n-blue-9 opacity-15"
            />
            <p class="relative m-0 text-sm font-medium text-white/70">
              {{ $t('SEUS_POSTS.RANGE', { days: dias }) }}
            </p>
            <p
              v-if="perfil.antigo"
              data-seus-posts-antigo
              class="relative m-0 flex items-center gap-1.5 text-sm text-white/80"
            >
              <span
                class="i-lucide-history size-4 shrink-0"
                aria-hidden="true"
              />
              {{ $t('SEUS_POSTS.STALE') }}
            </p>
            <div class="relative flex flex-col gap-2">
              <h2
                class="m-0 max-w-3xl text-balance text-2xl font-bold leading-tight tracking-tight text-white tabular-nums sm:text-3xl"
              >
                {{ manchete }}
              </h2>
              <p
                v-if="mudancaDaManchete"
                data-seus-posts-mudanca
                class="m-0 flex items-start gap-1.5 text-base font-medium text-white/90"
              >
                <span
                  :class="
                    mudancaDaManchete.tom === 'sobe'
                      ? 'i-lucide-trending-up text-n-teal-9'
                      : mudancaDaManchete.tom === 'desce'
                        ? 'i-lucide-trending-down text-n-ruby-9'
                        : 'i-lucide-equal'
                  "
                  class="mt-0.5 size-5 shrink-0"
                  aria-hidden="true"
                />
                {{ mudancaDaManchete.texto }}
              </p>
              <p class="m-0 text-sm text-white/70">
                {{ $t(`SEUS_POSTS.HEADLINE.ACCOUNT_NOTE.${perfil.rede}`) }}
              </p>
            </div>
          </div>

          <!-- Os números num painel, na grade fixa do painel de Anúncios: 2 colunas, 4 no desktop largo. -->
          <section
            data-seus-posts-numeros
            class="flex flex-col gap-4 rounded-2xl bg-n-solid-1 p-5 ring-1 ring-inset ring-n-weak sm:p-6"
          >
            <div class="flex flex-col gap-1">
              <h2 class="m-0 text-sm font-semibold text-n-slate-11">
                {{ tituloDosNumeros }}
              </h2>
              <p
                data-seus-posts-legenda
                class="m-0 flex items-start gap-1.5 text-sm text-n-slate-11"
              >
                <span
                  class="i-lucide-megaphone mt-0.5 size-3.5 shrink-0 text-n-slate-10"
                  aria-hidden="true"
                />
                {{ legenda }}
              </p>
            </div>
            <dl
              class="m-0 grid grid-cols-2 gap-3"
              :class="
                quadros.length === 4 ? 'sm:grid-cols-4' : 'sm:grid-cols-3'
              "
            >
              <NumeroQuadro
                v-for="quadro in quadros"
                :key="quadro.nome"
                :data-seus-posts-quadro="quadro.nome"
                :label="quadro.label"
                :valor="quadro.valor"
                :mudanca="quadro.mudanca"
                :extra="quadro.extra"
                :anuncio="quadro.anuncio"
                :tem-mudanca="quadros.some(q => q.mudanca)"
                :tem-nota="quadros.some(q => q.extra)"
              />
            </dl>
            <!-- Embaixo da grade, junto da ajuda: no celular, no cabeçalho ele separava a legenda dos quadros. -->
            <div
              class="-mb-2 flex flex-wrap items-start justify-between gap-x-6"
            >
              <details class="group text-sm text-n-slate-11">
                <summary
                  class="inline-flex min-h-11 cursor-pointer list-none items-center gap-1 rounded-lg font-medium text-n-blue-11 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
                >
                  <span
                    class="i-lucide-chevron-right size-4 transition-transform group-open:rotate-90"
                    aria-hidden="true"
                  />
                  {{ $t('SEUS_POSTS.TILES.WHAT_IS') }}
                </summary>
                <dl class="m-0 grid gap-x-6 gap-y-1 pb-1 ps-5 lg:grid-cols-3">
                  <div v-for="quadro in ajudas" :key="quadro.nome">
                    <dt class="inline font-semibold">
                      {{
                        $t('SEUS_POSTS.TILES.HELP_TERM', { name: quadro.label })
                      }}
                    </dt>
                    {{ ' ' }}
                    <dd class="m-0 inline">{{ quadro.ajuda }}</dd>
                  </div>
                </dl>
              </details>
              <button
                v-if="verConversas"
                type="button"
                data-seus-posts-ver-conversas
                class="inline-flex min-h-11 items-center gap-1.5 rounded-xl border-0 bg-transparent p-0 text-sm font-medium text-n-blue-11 hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
                @click="abrirConversas"
              >
                {{ $t('SEUS_POSTS.MESSAGES.OPEN') }}
                <span
                  class="i-lucide-arrow-right size-3.5"
                  aria-hidden="true"
                />
              </button>
            </div>
          </section>

          <!-- F2: o que pede gente agora, logo acima da grade. -->
          <EsperandoVoce
            v-if="esperandoNoTotal && !acabouDeLiberar && !comVenda"
            v-bind="quemEspera"
            :vendo="filtro === 'waiting'"
            @ver="verEsperando"
          />
          <!-- F2 na Página, sem a permissão de comentários: os números ficam; aqui, o que falta para ver quem espera. -->
          <div
            v-else-if="
              perfil.esperandoStatus === 'needs_permission' && !faltaLiberar
            "
            data-seus-posts-comentarios-sem-permissao
            class="flex flex-col gap-3 rounded-2xl bg-n-solid-1 px-5 py-4 ring-1 ring-inset ring-n-weak sm:flex-row sm:items-center sm:justify-between sm:px-6"
          >
            <p class="m-0 flex items-center gap-3 text-sm text-n-slate-12">
              <span
                class="i-lucide-lock-keyhole size-5 shrink-0 text-n-slate-10"
                aria-hidden="true"
              />
              {{
                podeLiberar
                  ? $t('SEUS_POSTS.COMMENTS_ACCESS.TEXT')
                  : $t('SEUS_POSTS.COMMENTS_ACCESS.ASK_ADMIN')
              }}
            </p>
            <Button
              v-if="podeLiberar"
              data-seus-posts-liberar-comentarios
              variant="faded"
              color="slate"
              icon="i-lucide-key-round"
              :label="$t('SEUS_POSTS.NO_PERMISSION.BUTTON')"
              class="!min-h-11 shrink-0 !rounded-xl max-sm:w-full"
              @click="liberar"
            />
          </div>

          <CuidandoFaixa
            v-if="postsCuidados.length"
            :posts="postsCuidados"
            :can-manage="podeMudarCuidado"
            :busy="mudandoTodos"
            @open="abrirCuidado"
            @pause-all="mudarTodos('paused')"
            @resume-all="mudarTodos('on')"
          />

          <!-- A grade num painel, como a lista de anúncios do painel de Anúncios. -->
          <section
            v-if="perfil.postsStatus !== 'needs_permission' || !faltaLiberar"
            ref="grade"
            class="flex scroll-mt-4 flex-col gap-5 rounded-2xl bg-n-solid-1 p-5 ring-1 ring-inset ring-n-weak sm:p-6"
            data-seus-posts-grade
          >
            <div
              class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between"
            >
              <div class="flex flex-col gap-1">
                <h2 class="m-0 text-sm font-semibold text-n-slate-11">
                  {{
                    filtro === 'waiting'
                      ? $t('SEUS_POSTS.POSTS.TITLE_WAITING', { days: dias })
                      : $t('SEUS_POSTS.POSTS.TITLE', { days: dias })
                  }}
                </h2>
                <p
                  v-if="perfil.postsCortados"
                  data-seus-posts-cortados
                  class="m-0 text-sm text-n-slate-11"
                >
                  {{ $t('SEUS_POSTS.POSTS.TRUNCATED') }}
                </p>
                <p
                  v-if="perfil.postsAntigos && !perfil.antigo"
                  data-seus-posts-posts-antigos
                  class="m-0 text-sm text-n-slate-11"
                >
                  {{ $t('SEUS_POSTS.POSTS.STALE') }}
                </p>
              </div>
              <!-- Só com alguém esperando há o que escolher; sem isso, o grupo não aparece. -->
              <div
                v-if="comEsperando.length"
                role="group"
                :aria-label="$t('SEUS_POSTS.POSTS.FILTER_LABEL')"
                class="sm:-my-2"
              >
                <div
                  class="flex flex-wrap gap-1 rounded-2xl bg-n-alpha-1 p-1 sm:w-max sm:flex-nowrap"
                >
                  <button
                    v-for="chave in ['all', 'waiting']"
                    :key="chave"
                    type="button"
                    :aria-pressed="filtro === chave"
                    :data-seus-posts-filtro="chave"
                    class="min-h-11 shrink-0 whitespace-nowrap rounded-xl border-0 px-3 text-sm font-medium focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
                    :class="
                      filtro === chave
                        ? 'bg-n-solid-1 text-n-slate-12 shadow-sm'
                        : 'bg-transparent text-n-slate-11 hover:text-n-slate-12'
                    "
                    @click="filtro = chave"
                  >
                    {{
                      $t(`SEUS_POSTS.POSTS.FILTERS.${chave}`, { days: dias })
                    }}
                    <span class="ms-1.5 tabular-nums text-n-slate-11">
                      {{
                        chave === 'waiting' ? comEsperando.length : posts.length
                      }}
                    </span>
                  </button>
                </div>
              </div>
            </div>
            <EstadoVazio
              v-if="perfil.postsStatus === 'needs_permission'"
              data-seus-posts-posts-sem-permissao
              icon="i-lucide-lock-keyhole"
              :titulo="$t(`SEUS_POSTS.NO_PERMISSION.${perfil.rede}`)"
              :texto="
                podeLiberar
                  ? $t(`SEUS_POSTS.NO_PERMISSION.TEXT_${perfil.rede}`)
                  : $t('SEUS_POSTS.NO_PERMISSION.ASK_ADMIN')
              "
              :botao="podeLiberar ? $t('SEUS_POSTS.NO_PERMISSION.BUTTON') : ''"
              botao-icon="i-lucide-key-round"
              @acao="liberar"
            />
            <EstadoVazio
              v-else-if="perfil.postsStatus === 'unavailable'"
              data-seus-posts-posts-indisponiveis
              role="alert"
              icon="i-lucide-cloud-off"
              :titulo="$t('SEUS_POSTS.POSTS.UNAVAILABLE.TITLE')"
              :texto="$t('SEUS_POSTS.POSTS.UNAVAILABLE.TEXT')"
              :botao="$t('SEUS_POSTS.ERROR.RETRY')"
              botao-icon="i-lucide-refresh-cw"
              @acao="carregar"
            />
            <ul
              v-else
              class="m-0 grid list-none items-stretch gap-5 p-0 sm:grid-cols-2 xl:grid-cols-3"
            >
              <li v-for="post in postsVisiveis" :key="post.id" class="flex">
                <PostCard
                  :post="post"
                  :to="linkDoPost(post)"
                  :com-esperando="perfil.esperandoStatus === 'ok'"
                  :veredito="vereditoDe(post)"
                  :destaque="post.id === melhorPost?.id"
                  :cuidado="cuidadoDe(post)"
                  class="w-full"
                />
              </li>
            </ul>
          </section>
        </template>
      </template>
    </div>
  </section>
</template>
