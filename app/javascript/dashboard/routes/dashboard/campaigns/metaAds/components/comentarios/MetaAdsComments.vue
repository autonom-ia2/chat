<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import MetaAdsCommentRow from './MetaAdsCommentRow.vue';
import { useComentarioProcurado } from '../../comentariosIa/useComentarioProcurado';
import AvisoDoComentario from '../../comentariosIa/AvisoDoComentario.vue';

// Anúncios da Meta: os comentários do anúncio, uma aba por lugar onde ele aparece (Instagram #2196, Facebook #2197).
// Cada aba traz o seu adaptador (comentariosInstagram.js, comentariosFacebook.js), todos na mesma forma, sempre com o
// anúncio primeiro (o servidor só age em comentário do post do anúncio): listar(adId, { locale }), mais(adId, cursor),
// responder(adId, id, texto), ocultar(adId, id, hidden), apagar(adId, id), privado(adId, id, texto) e
// entrar(status, adId). Esta casca não sabe de plataforma. Aba sem post (`no_post`) não aparece; sem nenhuma aba, a seção some.
//
// O que a dona procura é quem ficou sem resposta: o selo e a contagem da aba são só desses (sem resposta pública da
// própria conta e sem resposta no privado). A lista começa curta e cresce com "Ver mais comentários".
//
// Uma aba pode trazer uma linha fixa no topo (`<ABA>.NOTE`): no Facebook, que a resposta é só pública.
//
// Ver é `meta_ads_view`; responder, ocultar, apagar e responder no privado só com `canManage` (`meta_ads_manage`).
// Aba que não pode ser lida (`needs_login`, `not_connected`, `no_inbox`, `not_inbox_member`) mostra um cartão com o
// motivo. Ler e agir pedem ver a caixa da rede (Instagram #2358, Facebook #2359): fora dela, `not_inbox_member`. O
// botão do cartão é de quem pode resolver: entrar de novo, `canManage`; conectar a caixa que falta (`no_inbox`,
// #2359), `canCreateInbox` (`inbox_manage`). A aba pode afinar quem entra com `podeEntrar(status)` (no Instagram,
// conectar pede inbox_manage e entrar de novo pede também integration_manage, #2358). Os demais leem a quem pedir
// (`<STATUS>_ASK`). Sem `<STATUS>_BUTTON` (fora da caixa), não há botão.
// Apagar some com o comentário de vez: pede confirmação citando o texto. Depois de cada ação a aba é lida de novo.
const props = defineProps({
  adId: { type: String, required: true },
  // [{ key: 'INSTAGRAM' | 'FACEBOOK', adaptador, podeEntrar?(status) }]
  abas: { type: Array, required: true },
  canManage: { type: Boolean, default: false },
  canCreateInbox: { type: Boolean, default: false },
  // #4039: { id, rede, escrever }, o comentário em que a lista abre (quem veio do "Responder no anúncio"), ou null.
  procurado: { type: Object, default: null },
});
// `foco`: a página mostra só o comentário procurado, ou volta a mostrar tudo.
const emit = defineEmits(['voltar', 'foco']);

const { t, te, locale } = useI18n();

const KEY = 'CRM_KANBAN.META_ADS_HUB.GESTAO.COMMENTS';
const FIRST_PAGE = 3;
const QUOTE_LIMIT = 140;
const ICONS = {
  INSTAGRAM: 'i-lucide-instagram',
  FACEBOOK: 'i-lucide-facebook',
};

const results = ref({});
const failed = ref({});
const loading = ref(true);
const active = ref(null);
const shown = ref(FIRST_PAGE);
const loadingMore = ref(false);
const deleting = ref(null);
const deleteDialog = ref(null);
const busy = ref(false);
const tabRefs = ref([]);

const visible = computed(() =>
  props.abas.filter(aba => {
    const result = results.value[aba.key];
    return failed.value[aba.key] || (result && result.status !== 'no_post');
  })
);
const current = computed(
  () => visible.value.find(aba => aba.key === active.value) || visible.value[0]
);
const result = computed(() => results.value[current.value?.key] || null);
const status = computed(() => result.value?.status || 'ready');
const BLOCKED = [
  'needs_login',
  'not_connected',
  'no_inbox',
  'not_inbox_member',
];
const blocked = computed(() => BLOCKED.includes(status.value));
const statusKey = computed(
  () => `${KEY}.${current.value?.key}.${status.value.toUpperCase()}`
);
const canFix = computed(() => {
  if (status.value === 'no_inbox') return props.canCreateInbox;
  return props.canManage && (current.value.podeEntrar?.(status.value) ?? true);
});
const showFix = computed(() => canFix.value && te(`${statusKey.value}_BUTTON`));
const showAsk = computed(() => !canFix.value && te(`${statusKey.value}_ASK`));
const unknownAuthorKey = computed(
  () => `${KEY}.${current.value.key}.UNKNOWN_AUTHOR`
);

const isUnanswered = comment =>
  !comment.author?.is_page &&
  !comment.hidden &&
  !comment.private_reply &&
  !comment.replies?.some(reply => reply.author?.is_page);
// O privado sem a confirmação da Meta, e nada mais, ainda pede que a pessoa confira.
const needsCheck = comment =>
  isUnanswered({ ...comment, private_reply: null }) &&
  comment.private_reply?.confirmed === false;
const unansweredCount = key =>
  (results.value[key]?.comments || []).filter(isUnanswered).length;

const comments = computed(() =>
  (result.value?.comments || []).slice(0, shown.value)
);
const canShowMore = computed(
  () =>
    (result.value?.comments?.length || 0) > shown.value ||
    Boolean(result.value?.next_cursor)
);

// Quantas páginas de cada aba estão à vista: depois de uma ação, a lista volta com as mesmas (#4039).
const pages = {};
const nextPage = async (aba = current.value, { avisar = true } = {}) => {
  const { adId } = props;
  loadingMore.value = true;
  try {
    const data = await aba.adaptador.mais(
      adId,
      results.value[aba.key].next_cursor
    );
    // A lista pode ter sido relida na espera (depois de uma resposta, por exemplo): a página entra na de agora, sem repetir ninguém.
    const now = results.value[aba.key];
    if (adId !== props.adId || !now?.comments) return false;
    const seen = new Set(now.comments.map(comment => comment.id));
    results.value = {
      ...results.value,
      [aba.key]: {
        ...now,
        comments: [
          ...now.comments,
          ...data.comments.filter(comment => !seen.has(comment.id)),
        ],
        next_cursor: data.next_cursor,
      },
    };
    pages[aba.key] = (pages[aba.key] || 1) + 1;
    return true;
  } catch {
    if (avisar) useAlert(t(`${KEY}.ERROR`));
    return false;
  } finally {
    loadingMore.value = false;
  }
};

// #4039: a aba do comentário procurado. Sem ela à vista, ou com ela sem leitura, a lista fica como sempre foi.
const wantedTab = computed(() =>
  visible.value.find(aba => aba.key === props.procurado?.rede?.toUpperCase())
);
const wantedResult = () => results.value[wantedTab.value?.key];
const { fase, procurar, marcar } = useComentarioProcurado({
  lista: () => wantedResult()?.comments || [],
  temMais: () => Boolean(wantedResult()?.next_cursor),
  lerMais: () => nextPage(wantedTab.value, { avisar: false }),
});
// Quem comentou depois pode empurrar o comentário procurado para a página seguinte: a releitura vai até ela.
const lostWanted = (aba, data) =>
  fase.value === 'achou' &&
  aba.key === wantedTab.value?.key &&
  !data.comments.some(({ id }) => id === props.procurado?.id);
const withOtherPages = async (aba, first) => {
  let data = first;
  let count = 1;
  while (
    data?.next_cursor &&
    count < (pages[aba.key] || 1) + (lostWanted(aba, data) ? 1 : 0)
  ) {
    // Uma página depende do cursor da anterior.
    // eslint-disable-next-line no-await-in-loop
    const next = await aba.adaptador.mais(props.adId, data.next_cursor);
    data = {
      ...data,
      comments: [...data.comments, ...next.comments],
      next_cursor: next.next_cursor,
    };
    count += 1;
  }
  return { data, count };
};

// `keep`: depois de uma ação que deu certo, a Meta não responder à releitura não tira da tela o que já estava nela.
// Só a leitura mais nova de cada aba vale: a que ficou para trás não repõe a lista de antes.
const reads = {};
const read = async (aba, { keep = false } = {}) => {
  const turn = (reads[aba.key] || 0) + 1;
  reads[aba.key] = turn;
  try {
    const { data, count } = await withOtherPages(
      aba,
      await aba.adaptador.listar(props.adId, { locale: locale.value })
    );
    if (turn !== reads[aba.key]) return;
    pages[aba.key] = Math.max(pages[aba.key] || 1, count);
    results.value = { ...results.value, [aba.key]: data };
    failed.value = { ...failed.value, [aba.key]: false };
  } catch {
    if (keep || turn !== reads[aba.key]) return;
    failed.value = { ...failed.value, [aba.key]: true };
  }
};

let loads = 0;
const find = async () => {
  if (wantedTab.value) active.value = wantedTab.value.key;
  // #4009: a leitura falhou: lê mais uma vez antes de dizer. Se falhar de novo, quem veio por uma pessoa fica no aviso, com o que fazer, e
  // não no topo do anúncio.
  if (props.procurado && failed.value[wantedTab.value?.key]) {
    const turn = loads;
    marcar('procurando');
    await read(wantedTab.value);
    // Nesse meio-tempo a lista pode ter recomeçado, ou a pessoa pode ter trocado de aba.
    if (turn !== loads || fase.value !== 'procurando') return;
    if (failed.value[wantedTab.value?.key]) {
      marcar('falhou');
      return;
    }
  }
  const ready = wantedResult()?.status === 'ready';
  await procurar(ready ? props.procurado.id : null);
};
// Quem comentou depois empurra a lista para baixo: o comentário procurado continua à vista.
watch(
  () =>
    fase.value === 'achou'
      ? (wantedResult()?.comments || []).findIndex(
          ({ id }) => id === props.procurado?.id
        )
      : -1,
  index => {
    shown.value = Math.max(shown.value, index + 1);
  }
);
const isWanted = comment =>
  fase.value === 'achou' && comment.id === props.procurado?.id;
const wantedDone = computed(() => {
  const comment = wantedResult()?.comments?.find(
    ({ id }) => id === props.procurado?.id
  );
  return !comment || !(isUnanswered(comment) || needsCheck(comment));
});
const focused = computed(() => fase.value !== '');
watch(
  () => (loading.value ? Boolean(props.procurado) : focused.value),
  foco => emit('foco', foco),
  { immediate: true }
);
// Fora da tela, a lista não segura a página no foco: o carregamento e o erro dela têm de aparecer.
onBeforeUnmount(() => emit('foco', false));
const panel = ref(null);
const seeAll = async () => {
  procurar(null);
  await nextTick();
  const row = [...panel.value.querySelectorAll('[data-ad-comment]')].find(
    ({ dataset }) => dataset.commentId === props.procurado.id
  );
  (row || panel.value).scrollIntoView({ block: row ? 'center' : 'start' });
  (row?.querySelector('textarea') || row)?.focus({ preventScroll: true });
};
const retry = async () => {
  await read(current.value);
  find();
};

// O carregamento que ficou para trás não encerra o mais novo: a tela diria que não há comentários antes de ler.
const load = async () => {
  loads += 1;
  const turn = loads;
  loading.value = true;
  Object.keys(pages).forEach(key => delete pages[key]);
  results.value = {};
  failed.value = {};
  shown.value = FIRST_PAGE;
  await Promise.all(props.abas.map(aba => read(aba)));
  if (turn !== loads) return;
  loading.value = false;
  find();
};

// O idioma do painel pode chegar depois da primeira leitura: a lista é lida de novo nele, antes de qualquer ação.
watch([() => props.adId, locale], load);
watch(
  () => props.procurado?.id,
  () => !loading.value && find()
);
onMounted(load);

const select = async index => {
  const aba = visible.value[index];
  if (!aba) return;
  active.value = aba.key;
  shown.value = FIRST_PAGE;
  // Trocou de aba: a procura acaba, e voltar não abre a caixa de resposta de novo.
  procurar(null);
  await nextTick();
  tabRefs.value[index]?.focus();
};

// Abas no padrão WAI-ARIA: setas trocam de aba, Home e End vão às pontas.
const onTabKey = (event, index) => {
  const last = visible.value.length - 1;
  const next = {
    ArrowRight: index === last ? 0 : index + 1,
    ArrowLeft: index === 0 ? last : index - 1,
    Home: 0,
    End: last,
  }[event.key];
  if (next === undefined) return;
  event.preventDefault();
  select(next);
};

// Primeiro mostra o que já veio; quando acaba, pede a próxima página à Meta.
const more = async () => {
  if (result.value.comments.length > shown.value || (await nextPage()))
    shown.value += FIRST_PAGE * 2;
};

// Toda ação: chama o adaptador, avisa e lê a aba de novo. Recusa da Meta vira aviso, sem tirar nada da tela: numa
// resposta, o texto digitado continua na caixa (ACTION_ERROR); ao ocultar ou apagar, nada mudou (MANAGE_ERROR).
// Quando o servidor diz o motivo (`ERRORS.<CODE>`: privado já enviado, prazo vencido, falta permissão…), o aviso diz
// esse motivo; sem permissão ou sem a caixa da Página (#2359), a aba é lida de novo e mostra o cartão. O texto da
// própria aba (`<ABA>.ERRORS.<CODE>`, que diz a rede certa) vem antes do comum.
const REREAD = ['NEEDS_LOGIN', 'NO_INBOX', 'NOT_INBOX_MEMBER'];
const errorKey = (aba, code, failure) =>
  [`${KEY}.${aba.key}.ERRORS.${code}`, `${KEY}.ERRORS.${code}`].find(
    key => code && te(key)
  ) || `${KEY}.${failure}`;

const act = async (
  call,
  done,
  { failure = 'ACTION_ERROR', wait = true } = {}
) => {
  const aba = current.value;
  try {
    await call(aba.adaptador);
    useAlert(t(`${KEY}.${done}`));
    const reading = read(aba, { keep: true });
    if (wait) await reading;
    return true;
  } catch (error) {
    const code = String(error?.response?.data?.error || '').toUpperCase();
    useAlert(t(errorKey(aba, code, failure)));
    if (REREAD.includes(code) || code.startsWith('PRIVATE_REPLY'))
      await read(aba);
    return false;
  }
};

// Entrar de novo (ou conectar) sai do painel para o login do Instagram. Trocar a credencial da caixa é de quem
// administra as integrações: sem essa permissão, o servidor recusa e o aviso diz a quem pedir.
const login = async state => {
  try {
    await current.value.adaptador.entrar?.(state, props.adId);
  } catch (error) {
    const forbidden = error?.response?.status === 403;
    useAlert(t(`${KEY}.${forbidden ? 'LOGIN_ADMIN' : 'ACTION_ERROR'}`));
  }
};

const authorName = comment =>
  comment.author?.username
    ? `@${comment.author.username}`
    : comment.author?.name || t(unknownAuthorKey.value);

const quote = comment => {
  const text = (comment.text || '').trim();
  return text.length > QUOTE_LIMIT
    ? `${text.slice(0, QUOTE_LIMIT).trimEnd()}…`
    : text;
};

const acoes = {
  responder: (comment, texto) =>
    act(
      adaptador => adaptador.responder(props.adId, comment.id, texto),
      'REPLY_DONE',
      // A resposta saiu: a caixa fecha já, sem esperar as páginas voltarem da Meta.
      { wait: false }
    ),
  privado: (comment, texto) =>
    act(
      adaptador => adaptador.privado(props.adId, comment.id, texto),
      'PRIVATE_DONE'
    ),
  liberar: comment =>
    act(
      adaptador => adaptador.liberar(props.adId, comment.id),
      'PRIVATE_RELEASED'
    ),
  ocultar: (comment, hidden) =>
    act(
      adaptador => adaptador.ocultar(props.adId, comment.id, hidden),
      hidden ? 'HIDE_DONE' : 'SHOW_DONE',
      { failure: 'MANAGE_ERROR' }
    ),
  apagar: comment => {
    deleting.value = comment;
    deleteDialog.value?.open();
  },
};

const confirmDelete = async () => {
  busy.value = true;
  await act(
    adaptador => adaptador.apagar(props.adId, deleting.value.id),
    'DELETE_DONE',
    { failure: 'MANAGE_ERROR' }
  );
  busy.value = false;
  deleteDialog.value?.close();
  deleting.value = null;
};

const tabCount = aba => {
  const count = unansweredCount(aba.key);
  return count ? t(`${KEY}.TAB_UNANSWERED`, { count }, count) : '';
};
</script>

<template>
  <div class="contents">
    <section
      v-if="loading || visible.length"
      data-ad-comments
      class="flex flex-col gap-4 rounded-2xl bg-n-solid-1 p-4 ring-1 ring-inset ring-n-weak sm:p-6"
    >
      <div
        v-show="!focused"
        class="flex flex-wrap items-center justify-between gap-2"
      >
        <h4 class="m-0 text-sm font-semibold text-n-slate-11">
          {{ $t(`${KEY}.TITLE`) }}
        </h4>
        <a
          v-if="result?.permalink_url"
          :href="result.permalink_url"
          target="_blank"
          rel="noopener noreferrer"
          data-ad-comments-open
          class="inline-flex min-h-11 items-center gap-1.5 rounded-xl text-sm font-medium text-n-blue-11 no-underline hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
        >
          {{ $t(`${KEY}.${current.key}.OPEN`) }}
          <span class="i-lucide-external-link size-3.5" aria-hidden="true" />
        </a>
      </div>

      <div v-if="loading" class="flex justify-center py-6">
        <Spinner />
      </div>

      <template v-else>
        <div
          v-if="visible.length > 1"
          v-show="!focused"
          role="tablist"
          :aria-label="$t(`${KEY}.TITLE`)"
          data-ad-comments-tabs
          class="flex gap-1 self-start rounded-xl bg-n-alpha-1 p-1 max-sm:self-stretch"
        >
          <button
            v-for="(aba, index) in visible"
            :id="`ad-comments-tab-${aba.key}`"
            :key="aba.key"
            :ref="el => (tabRefs[index] = el)"
            type="button"
            role="tab"
            :data-ad-comments-tab="aba.key"
            :aria-selected="aba.key === current.key"
            :aria-controls="`ad-comments-panel-${aba.key}`"
            :tabindex="aba.key === current.key ? 0 : -1"
            class="inline-flex min-h-11 min-w-0 flex-1 flex-wrap items-center justify-center gap-x-2 rounded-lg border-0 px-3 py-1.5 text-center text-sm font-medium focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand sm:flex-none sm:flex-nowrap sm:whitespace-nowrap sm:px-4"
            :class="
              aba.key === current.key
                ? 'bg-n-solid-1 text-n-slate-12 shadow-sm'
                : 'bg-transparent text-n-slate-11 hover:text-n-slate-12'
            "
            @click="select(index)"
            @keydown="onTabKey($event, index)"
          >
            <span class="inline-flex items-center gap-2">
              <span :class="ICONS[aba.key]" class="size-4" aria-hidden="true" />
              {{ $t(`${KEY}.${aba.key}.TAB`) }}
            </span>
            <span
              v-if="tabCount(aba)"
              data-ad-comments-tab-count
              class="text-xs font-normal text-n-slate-11"
            >
              {{ tabCount(aba) }}
            </span>
          </button>
        </div>

        <div
          :id="`ad-comments-panel-${current.key}`"
          ref="panel"
          role="tabpanel"
          :aria-labelledby="
            visible.length > 1 ? `ad-comments-tab-${current.key}` : undefined
          "
          class="flex flex-col gap-4"
        >
          <div
            v-if="failed[current.key] && !focused"
            data-ad-comments-error
            class="flex flex-col items-start gap-2"
          >
            <p class="m-0 text-sm text-n-slate-11">{{ $t(`${KEY}.ERROR`) }}</p>
            <button
              type="button"
              class="inline-flex min-h-11 items-center rounded-lg border-0 bg-n-alpha-2 px-4 text-sm font-medium text-n-slate-12 hover:bg-n-alpha-3"
              @click="retry"
            >
              {{ $t(`${KEY}.RETRY`) }}
            </button>
          </div>

          <div
            v-else-if="blocked"
            :data-ad-comments-state="status"
            class="flex flex-col items-start gap-3 rounded-xl bg-n-alpha-1 p-4"
          >
            <p class="m-0 text-base font-semibold text-n-slate-12">
              {{ $t(`${statusKey}_TITLE`) }}
            </p>
            <p class="m-0 text-sm text-n-slate-11">
              {{ $t(statusKey, { username: result.account?.username }) }}
            </p>
            <p
              v-if="showAsk"
              data-ad-comments-ask
              class="m-0 text-sm text-n-slate-11"
            >
              {{ $t(`${statusKey}_ASK`) }}
            </p>
            <button
              v-if="showFix"
              type="button"
              :data-ad-comments-action="status"
              class="inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-lg border-0 bg-n-brand px-4 text-sm font-medium text-white hover:bg-n-brand/90"
              @click="login(status)"
            >
              <span
                :class="ICONS[current.key]"
                class="size-4"
                aria-hidden="true"
              />
              {{ $t(`${statusKey}_BUTTON`) }}
            </button>
            <p
              v-if="showFix && $te(`${statusKey}_AFTER`)"
              class="m-0 text-sm text-n-slate-11"
            >
              {{ $t(`${statusKey}_AFTER`) }}
            </p>
          </div>

          <p
            v-else-if="!result?.comments?.length && !focused"
            data-ad-comments-empty
            class="m-0 text-sm text-n-slate-11"
          >
            {{ $t(`${KEY}.EMPTY`) }}
          </p>

          <template v-else>
            <p
              v-if="canManage && !focused && $te(`${KEY}.${current.key}.NOTE`)"
              data-ad-comments-note
              class="m-0 text-sm text-n-slate-11"
            >
              {{ $t(`${KEY}.${current.key}.NOTE`) }}
            </p>
            <ul
              v-show="!focused || fase === 'achou'"
              class="m-0 flex flex-col gap-5 p-0"
              data-ad-comments-list
            >
              <MetaAdsCommentRow
                v-for="comment in comments"
                v-show="!focused || comment.id === procurado?.id"
                :key="comment.id"
                :comment="comment"
                :can-manage="canManage"
                :unknown-author-key="unknownAuthorKey"
                :acoes="acoes"
                :unanswered="isUnanswered(comment)"
                :needs-check="needsCheck(comment)"
                :destaque="isWanted(comment)"
                :escrever="Boolean(procurado?.escrever)"
              />
            </ul>
            <button
              v-if="canShowMore && !focused"
              type="button"
              data-ad-comments-more
              :disabled="loadingMore"
              class="inline-flex min-h-11 items-center self-start whitespace-nowrap rounded-lg border-0 bg-n-alpha-1 px-4 text-sm font-medium text-n-slate-12 hover:bg-n-alpha-2"
              @click="more"
            >
              {{ $t(`${KEY}.MORE`) }}
            </button>
          </template>

          <AvisoDoComentario
            :fase="fase"
            :rede="procurado?.rede"
            no-anuncio
            :resolvido="wantedDone"
            @continuar="find"
            @voltar="emit('voltar')"
            @ver-todos="seeAll"
          />
        </div>
      </template>

      <Dialog
        ref="deleteDialog"
        type="alert"
        :title="
          deleting
            ? $t(`${KEY}.DELETE_TITLE`, { name: authorName(deleting) })
            : ''
        "
        :description="
          deleting ? $t(`${KEY}.DELETE_HINT`, { text: quote(deleting) }) : ''
        "
        :confirm-button-label="$t(`${KEY}.DELETE_CONFIRM`)"
        :cancel-button-label="$t(`${KEY}.CANCEL`)"
        :is-loading="busy"
        @confirm="confirmDelete"
      />
    </section>
  </div>
</template>
