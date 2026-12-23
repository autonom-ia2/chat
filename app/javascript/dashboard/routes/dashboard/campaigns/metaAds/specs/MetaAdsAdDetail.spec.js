import { computed, ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import MetaAdsAdDetail from '../components/MetaAdsAdDetail.vue';
import CrmMetaAdsConnectionAPI from 'dashboard/api/crmMetaAdsConnection';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { lerGestao } from '../gestaoDoAnuncio';
import comentariosInstagram from '../components/comentarios/comentariosInstagram';
import MetaAdsAdStatus from '../components/MetaAdsAdStatus.vue';
import MetaAdsComments from '../components/comentarios/MetaAdsComments.vue';
import CuidarAnuncioEntrada from '../comentariosIa/CuidarAnuncioEntrada.vue';

// Permissões negadas no teste; o resto passa (administrador).
const { negadas } = vi.hoisted(() => ({ negadas: new Set() }));

vi.mock('dashboard/api/crmMetaAdsConnection', () => ({
  default: { panelAd: vi.fn(), adBudget: vi.fn() },
}));
// Gestão mínima (#2161): a flag meta_ads_gestao e a situação/post vêm do adaptador.
const flags = ref({});
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () =>
    computed(() => (_accountId, flag) => Boolean(flags.value[flag])),
}));
vi.mock('dashboard/composables/useCanManage', () => ({
  usePermissionGranted: key => computed(() => !negadas.has(key)),
}));
vi.mock('../gestaoDoAnuncio', () => ({ lerGestao: vi.fn() }));
// IA cuida dos comentários (#2212, B2): a entrada lê só o estado guardado.
vi.mock('dashboard/api/comentariosIa', () => ({
  default: {
    getCuidadosDosAnuncios: vi.fn(() =>
      Promise.resolve({ data: { cuidados: [] } })
    ),
  },
}));
// Comentários (#2196): o adaptador do Instagram responde sem chamar a API.
vi.mock('../components/comentarios/comentariosInstagram', async () => {
  const real = await vi.importActual(
    '../components/comentarios/comentariosInstagram'
  );
  return {
    default: {
      listar: vi.fn(),
      podeEntrar: real.podeEntrar,
      PERMISSOES_PARA_ENTRAR: real.PERMISSOES_PARA_ENTRAR,
    },
  };
});
const rota = vi.hoisted(() => ({ params: { accountId: '18' }, query: {} }));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn() }),
}));

const daily = count =>
  Array.from({ length: count }, (_, index) => ({
    date: `2026-09-${String(index + 1).padStart(2, '0')}`,
    spend: index % 2 ? 0 : 12.5,
    conversations: index % 3 ? 0 : 2,
  }));

const AD = {
  days: 7,
  from: '2026-09-01',
  to: '2026-09-07',
  currency: 'BRL',
  ad_id: '1',
  name: 'Capa (1080x1350)',
  thumbnail_url: 'https://scontent/capa.jpg',
  preview_url: 'https://fb.me/preview',
  campaign_name: 'Verão',
  adset_name: 'Mulheres 25-45',
  spend: 163.51,
  conversations: 12,
  quotes: 2,
  sales: 0,
  sales_value: 0,
  cost_per_sale: null,
  verdict: 'early',
  account_average_cost_per_sale: 210.4,
  reason: { kind: 'early', missing_conversations: 8, difference: null },
  daily: daily(7),
  quotes_list: [
    {
      card_id: 7,
      title: 'Virgínia',
      value: 842,
      status: 'open',
      stage_name: 'Proposta enviada',
      conversation_id: 99,
      waiting_since: '2026-09-03T10:00:00Z',
    },
    {
      card_id: 8,
      title: 'Lúcia',
      value: 500,
      status: 'won',
      stage_name: 'Venda',
      conversation_id: null,
      waiting_since: null,
    },
  ],
};

let mounted = null;
const mountDetail = async (props = {}, options = {}) => {
  mounted = mount(MetaAdsAdDetail, {
    props: { adId: '1', period: '7d', ...props },
    ...options,
    global: {
      mocks: { $t: (key, values) => `${key} ${JSON.stringify(values || {})}` },
      stubs: {
        Spinner: true,
        RouterLink: {
          props: ['to'],
          template: '<a :href="to"><slot /></a>',
        },
      },
    },
  });
  await flushPromises();
  return mounted;
};

const answer = ad => ({ data: { ad } });

describe('Anúncios da Meta · o anúncio por dentro (#1088, F3b)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    flags.value = {};
    rota.query = {};
    CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(answer(AD));
  });

  afterEach(() => {
    mounted?.unmount();
    mounted = null;
    vi.useRealTimers();
  });

  it('asks for the ad and period and shows name, campaign and ad set', async () => {
    const wrapper = await mountDetail();

    expect(CrmMetaAdsConnectionAPI.panelAd).toHaveBeenCalledWith('1', '7d');
    expect(wrapper.find('[data-ad-detail-name]').text()).toBe(
      'Capa (1080x1350)'
    );
    const context = wrapper.find('[data-ad-detail-context]').text();
    expect(context).toContain('AD_DETAIL.CAMPAIGN');
    expect(context).toContain('AD_DETAIL.ADSET');
    expect(wrapper.find('[data-ad-detail-image]').attributes('src')).toBe(
      'https://scontent/capa.jpg'
    );
  });

  it('swaps an image that does not load (expired Meta link) for the placeholder', async () => {
    const wrapper = await mountDetail();

    await wrapper.find('[data-ad-detail-image]').trigger('error');

    expect(wrapper.find('[data-ad-detail-image]').exists()).toBe(false);
    expect(wrapper.find('[data-ad-detail-placeholder]').exists()).toBe(true);
  });

  it('shows the verdict, the tiles and the early reason with the meanwhile block', async () => {
    const wrapper = await mountDetail();

    expect(wrapper.find('[data-verdict]').text()).toContain('VERDICT.EARLY');
    expect(wrapper.find('[data-ad-detail-tile="SALES"]').text()).toContain('0');
    expect(
      wrapper.find('[data-ad-detail-tile="CONVERSATIONS"]').text()
    ).toContain('12');
    const why = wrapper.find('[data-ad-detail-why]');
    expect(why.attributes('data-reason')).toBe('early');
    expect(why.text()).toContain('AD_DETAIL.REASON.EARLY');
    expect(wrapper.find('[data-ad-detail-meanwhile]').text()).toContain(
      '"count":2'
    );
  });

  it.each([
    ['no_sales', 'review', 'NO_SALES'],
    ['signal', 'signal', 'SIGNAL'],
    ['below_average', 'up', 'BELOW_AVERAGE'],
    ['near_average', 'keep', 'NEAR_AVERAGE'],
    ['above_average', 'review', 'ABOVE_AVERAGE'],
  ])('explains the %s reason in words', async (kind, verdict, key) => {
    CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(
      answer({
        ...AD,
        verdict,
        sales: 3,
        cost_per_sale: 150,
        reason: { kind, missing_conversations: 0, difference: 60.4 },
      })
    );
    const wrapper = await mountDetail();

    expect(wrapper.find('[data-ad-detail-why]').text()).toContain(
      `AD_DETAIL.REASON.${key}`
    );
    expect(wrapper.find('[data-ad-detail-meanwhile]').exists()).toBe(false);
    expect(wrapper.find('[data-verdict]').attributes('data-verdict')).toBe(
      verdict
    );
  });

  it('lists the quotes of the ad with the link to the conversation', async () => {
    const wrapper = await mountDetail();

    const open = wrapper.find('[data-ad-detail-quote="7"]');
    expect(open.text()).toContain('Virgínia');
    expect(open.text()).toContain('Proposta enviada');
    expect(open.text()).toContain('PANEL.STALLED_SINCE');
    expect(open.find('a').attributes('href')).toContain(
      '/app/accounts/18/conversations/99'
    );
    const won = wrapper.find('[data-ad-detail-quote="8"]');
    expect(won.find('[data-ad-detail-quote-won]').exists()).toBe(true);
    expect(won.find('a').exists()).toBe(false);
  });

  // #2075 — sem a chave de valores de venda, a proposta de outra pessoa vem sem valor; a da própria pessoa, com.
  it('shows the value only on the quotes that come with one', async () => {
    const [stalled, won] = AD.quotes_list;
    CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(
      answer({
        ...AD,
        sales_value: null,
        value_hidden: true,
        quotes_list: [{ ...stalled, value: null, value_hidden: true }, won],
      })
    );
    const wrapper = await mountDetail();

    const hidden = wrapper.find('[data-ad-detail-quote="7"]');
    expect(hidden.text()).toContain('Virgínia');
    expect(hidden.text()).not.toMatch(/R\$|842/);
    expect(wrapper.find('[data-ad-detail-quote="8"]').text()).toContain('500');
  });

  it('draws one bar per day and a dot only on days with conversations', async () => {
    CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(
      answer({ ...AD, daily: daily(30) })
    );
    const wrapper = await mountDetail({ period: '30d' });

    expect(wrapper.findAll('[data-ad-detail-bar]')).toHaveLength(30);
    expect(wrapper.findAll('[data-ad-detail-dot]')).toHaveLength(10);
  });

  it('says so when the ad has no data', async () => {
    CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(answer(null));
    const wrapper = await mountDetail();

    expect(wrapper.find('[data-ad-detail-empty]').exists()).toBe(true);
    expect(wrapper.find('[data-ad-detail-back]').exists()).toBe(true);
  });

  it('back asks the panel to close the ad', async () => {
    const wrapper = await mountDetail();

    await wrapper.find('[data-ad-detail-back]').trigger('click');

    expect(wrapper.emitted('back')).toHaveLength(1);
  });

  it('drops the answer of a period that is no longer chosen', async () => {
    const wrapper = await mountDetail();
    let slow;
    CrmMetaAdsConnectionAPI.panelAd
      .mockReturnValueOnce(
        new Promise(resolve => {
          slow = resolve;
        })
      )
      .mockResolvedValueOnce(answer({ ...AD, days: 7, conversations: 5 }));

    await wrapper.setProps({ period: '30d' });
    await wrapper.setProps({ period: '7d' });
    await flushPromises();
    slow(answer({ ...AD, days: 30, conversations: 999 }));
    await flushPromises();

    const tile = wrapper.find('[data-ad-detail-tile="CONVERSATIONS"]').text();
    expect(tile).toContain('5');
    expect(tile).not.toContain('999');
  });

  it('reloads on the realtime event', async () => {
    await mountDetail();

    emitter.emit(BUS_EVENTS.CRM_META_ADS_INSIGHTS_UPDATED, { account_id: 18 });
    await flushPromises();

    expect(CrmMetaAdsConnectionAPI.panelAd).toHaveBeenCalledTimes(2);
  });

  it('counts the open quotes from the ad numbers, not from the list cut at 20', async () => {
    CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(
      answer({ ...AD, quotes: 35, sales: 0 })
    );
    const wrapper = await mountDetail();

    expect(wrapper.find('[data-ad-detail-meanwhile]').text()).toContain(
      '"count":35'
    );
  });

  it('without a sale shows what exists instead of two dashes on top', async () => {
    const wrapper = await mountDetail();

    const keys = wrapper
      .findAll('[data-ad-detail-tile]')
      .map(tile => tile.attributes('data-ad-detail-tile'));
    expect(keys).toEqual(['SPEND', 'CONVERSATIONS', 'QUOTES', 'SALES']);
  });

  // #2521: o anúncio que não abre conversa mostra a medida do destino e para onde leva, sem "Por quê".
  it('an ad outside conversations shows the measure of its destination and where it leads', async () => {
    CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(
      answer({
        ...AD,
        verdict: null,
        reason: null,
        outside: true,
        destination: 'profile',
        link_clicks: 400,
        post_engagement: 430,
        impressions: 10000,
        leads: 0,
      })
    );
    const wrapper = await mountDetail();

    expect(
      wrapper
        .findAll('[data-ad-detail-tile]')
        .map(tile => tile.attributes('data-ad-detail-tile'))
    ).toEqual(['SPEND', 'PROFILE', 'ENGAGEMENT', 'SHOWN']);
    expect(wrapper.find('[data-ad-detail-why]').exists()).toBe(false);
    const destination = wrapper.find('[data-ad-detail-destination]');
    expect(destination.attributes('data-destination')).toBe('profile');
    expect(destination.text()).toContain('AD_DETAIL.DESTINATION');
    expect(destination.text()).toContain('DESTINATIONS.PROFILE');
    // O gráfico fica só com o gasto: sem ponto, legenda nem coluna de conversas.
    expect(wrapper.text()).toContain('AD_DETAIL.CHART_TITLE_SPEND');
    expect(wrapper.text()).not.toContain('AD_DETAIL.LEGEND_CONVERSATIONS');
    expect(wrapper.find('[data-ad-detail-chart-scale]').text()).toContain(
      'AD_DETAIL.CHART_SCALE_SPEND'
    );
    expect(wrapper.findAll('[data-ad-detail-dot]')).toHaveLength(0);
    expect(wrapper.findAll('[data-ad-detail-bar]').length).toBeGreaterThan(0);
  });

  it('says how many were messaged privately and how many replied, only when someone was', async () => {
    CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(
      answer({ ...AD, private_replies: { sent: 5, replied: 2 } })
    );
    let wrapper = await mountDetail();
    const line = wrapper.find('[data-ad-detail-private-replies]').text();
    expect(line).toContain('PRIVATE_REPLIES.SENT {"count":5}');
    expect(line).toContain('PRIVATE_REPLIES.REPLIED {"count":2}');
    wrapper.unmount();

    CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(
      answer({ ...AD, private_replies: { sent: 0, replied: 0 } })
    );
    wrapper = await mountDetail();
    expect(wrapper.find('[data-ad-detail-private-replies]').exists()).toBe(
      false
    );
  });

  it('with a sale puts cost per sale next to the account average', async () => {
    CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(
      answer({
        ...AD,
        verdict: 'up',
        sales: 3,
        cost_per_sale: 150,
        reason: { kind: 'below_average', difference: 60.4 },
      })
    );
    const wrapper = await mountDetail();

    const keys = wrapper
      .findAll('[data-ad-detail-tile]')
      .map(tile => tile.attributes('data-ad-detail-tile'));
    expect(keys).toEqual([
      'COST_PER_SALE',
      'AVERAGE',
      'SALES',
      'CONVERSATIONS',
    ]);
  });

  it('the meanwhile button takes the person to the quotes list', async () => {
    const scroll = vi.fn();
    Element.prototype.scrollIntoView = scroll;
    const wrapper = await mountDetail({}, { attachTo: document.body });

    const see = wrapper.find('[data-ad-detail-meanwhile-see]');
    expect(see.classes()).toContain('min-h-11');
    await see.trigger('click');

    expect(scroll).toHaveBeenCalled();
    expect(document.activeElement.textContent).toContain(
      'AD_DETAIL.QUOTES_TITLE'
    );
    delete Element.prototype.scrollIntoView;
  });

  it('shows campaign and ad set names without repeating the label in the sentence', async () => {
    const wrapper = await mountDetail();

    const context = wrapper.find('[data-ad-detail-context]').text();
    expect(context).toContain('Verão');
    expect(context).toContain('Mulheres 25-45');
    expect(context).toContain('AD_DETAIL.CAMPAIGN {}');
  });

  it('gives the numbers of each day in a table, for touch and screen readers', async () => {
    const wrapper = await mountDetail();

    expect(
      wrapper.find('[data-ad-detail-chart]').attributes('aria-hidden')
    ).toBe('true');
    expect(wrapper.findAll('[data-ad-detail-day]')).toHaveLength(7);
    expect(wrapper.find('[data-ad-detail-chart-scale]').text()).toContain(
      'AD_DETAIL.CHART_SCALE'
    );
  });

  it('turns a failed first read into a message with try again, not an endless spinner', async () => {
    CrmMetaAdsConnectionAPI.panelAd.mockRejectedValueOnce(new Error('500'));
    const wrapper = await mountDetail();

    expect(wrapper.find('spinner-stub').exists()).toBe(false);
    expect(wrapper.find('[data-ad-detail-error]').exists()).toBe(true);

    await wrapper.find('[data-ad-detail-retry]').trigger('click');
    await flushPromises();

    expect(CrmMetaAdsConnectionAPI.panelAd).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-ad-detail-error]').exists()).toBe(false);
    expect(wrapper.find('[data-ad-detail-name]').exists()).toBe(true);
  });

  it('keeps the numbers on screen when a later read fails', async () => {
    const wrapper = await mountDetail();
    CrmMetaAdsConnectionAPI.panelAd.mockRejectedValueOnce(new Error('500'));

    emitter.emit(BUS_EVENTS.CRM_META_ADS_INSIGHTS_UPDATED, { account_id: 18 });
    await flushPromises();

    expect(wrapper.find('[data-ad-detail-name]').exists()).toBe(true);
    expect(wrapper.find('[data-ad-detail-error]').exists()).toBe(false);
  });
  it('shows the comments only with the Instagram comments flag on (#2196)', async () => {
    lerGestao.mockResolvedValue(null);
    flags.value = { meta_ads_gestao: true };
    const off = await mountDetail();
    expect(off.find('[data-ad-comments]').exists()).toBe(false);
    off.unmount();

    comentariosInstagram.listar.mockResolvedValue({
      status: 'ready',
      account: { username: 'lojaexemplo' },
      comments: [],
      total: 0,
      next_cursor: null,
    });
    flags.value = {
      meta_ads_gestao: true,
      meta_ads_comentarios_instagram: true,
    };
    const on = await mountDetail();
    expect(on.find('[data-ad-comments]').exists()).toBe(true);
    expect(on.find('[data-ad-comments-empty]').exists()).toBe(true);
  });

  // #2520: one flag rule for comments and care (the network comments flag + the care flag); the ad management flag
  // does not hide them. Without it there is no live read, so the signal is the spend.
  it('without meta_ads_gestao, an ad with spend still shows the comments and the AI care entry (#2520)', async () => {
    comentariosInstagram.listar.mockResolvedValue({
      status: 'ready',
      account: { username: 'lojaexemplo' },
      comments: [],
      total: 0,
      next_cursor: null,
    });
    flags.value = {
      meta_ads_comentarios_instagram: true,
      meta_ads_comentarios_ia: true,
    };
    const wrapper = await mountDetail();

    expect(lerGestao).not.toHaveBeenCalled();
    expect(wrapper.find('[data-ad-comments]').exists()).toBe(true);
    expect(wrapper.findComponent(CuidarAnuncioEntrada).exists()).toBe(true);
    expect(wrapper.find('[data-ad-status]').exists()).toBe(false);
  });

  it('shows the AI comment care entry only with meta_ads_comentarios_ia, next to the comments (#2212)', async () => {
    lerGestao.mockResolvedValue(null);
    comentariosInstagram.listar.mockResolvedValue({
      status: 'ready',
      account: { username: 'lojaexemplo' },
      comments: [],
      total: 0,
      next_cursor: null,
    });
    flags.value = {
      meta_ads_gestao: true,
      meta_ads_comentarios_instagram: true,
    };
    const off = await mountDetail();
    expect(off.findComponent(CuidarAnuncioEntrada).exists()).toBe(false);
    off.unmount();

    flags.value = { ...flags.value, meta_ads_comentarios_ia: true };
    const on = await mountDetail();
    expect(on.findComponent(CuidarAnuncioEntrada).props()).toMatchObject({
      adId: '1',
      canManage: true,
    });
  });

  it('without any network comment flag, no AI comment care entry, like the server (#2212)', async () => {
    lerGestao.mockResolvedValue(null);
    flags.value = { meta_ads_gestao: true, meta_ads_comentarios_ia: true };

    const wrapper = await mountDetail();

    expect(wrapper.findComponent(CuidarAnuncioEntrada).exists()).toBe(false);
  });

  // #2358: entrar de novo com o Instagram pede integration_manage e inbox_manage; a aba recebe essa régua ligada às
  // permissões reais.
  it('wires the Instagram login rule to integration_manage and inbox_manage (#2358)', async () => {
    flags.value = {
      meta_ads_gestao: true,
      meta_ads_comentarios_instagram: true,
    };

    const canLogIn = async (deniedKeys, status) => {
      deniedKeys.forEach(key => negadas.add(key));
      const wrapper = await mountDetail();
      const [instagram] = wrapper.findComponent(MetaAdsComments).props('abas');
      const allowed = instagram.podeEntrar(status);
      negadas.clear();
      wrapper.unmount();
      return allowed;
    };

    expect(await canLogIn([], 'needs_login')).toBe(true);
    expect(await canLogIn(['integration_manage'], 'needs_login')).toBe(false);
    expect(await canLogIn(['inbox_manage'], 'needs_login')).toBe(false);
    expect(await canLogIn(['integration_manage'], 'not_connected')).toBe(true);
  });

  it('lets only who has inbox_manage connect the Page to Messenger (#2359)', async () => {
    flags.value = {
      meta_ads_gestao: true,
      meta_ads_comentarios_instagram: true,
    };
    expect(
      (await mountDetail())
        .findComponent(MetaAdsComments)
        .props('canCreateInbox')
    ).toBe(true);

    negadas.add('inbox_manage');
    const sem = await mountDetail();
    negadas.clear();
    expect(sem.findComponent(MetaAdsComments).props()).toMatchObject({
      canCreateInbox: false,
      canManage: true,
    });
  });

  // #4039
  it('sem números no período, quem veio responder uma pessoa ainda vê o título do anúncio', async () => {
    flags.value = {
      meta_ads_gestao: true,
      meta_ads_comentarios_instagram: true,
    };
    CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(answer(null));
    lerGestao.mockResolvedValue({ name: 'E-book' });
    const wrapper = await mountDetail();
    expect(wrapper.find('[data-ad-detail-titulo]').exists()).toBe(false);

    await wrapper.findComponent(MetaAdsComments).vm.$emit('foco', true);
    await flushPromises();
    expect(wrapper.find('[data-ad-detail-titulo]').text()).toBe('E-book');
    expect(
      wrapper.find('[data-ad-detail-empty]').attributes('data-fica')
    ).toBeUndefined();
    expect(wrapper.find('[data-ad-detail]').classes()).toContain(
      '[&>:not([data-fica])]:hidden'
    );

    // Trocar o período tira a lista da tela: o erro e o "tentar de novo" têm de aparecer.
    CrmMetaAdsConnectionAPI.panelAd.mockRejectedValue(new Error('rede'));
    await wrapper.setProps({ period: '30d' });
    await flushPromises();
    expect(wrapper.find('[data-ad-detail-error]').exists()).toBe(true);
    expect(wrapper.find('[data-ad-detail]').classes()).not.toContain(
      '[&>:not([data-fica])]:hidden'
    );
  });

  // #2335 — anúncio que nunca rodou ou parou antes do período: sem números, mas a conexão lê o anúncio ao vivo.
  const COMMENT_FLAGS = {
    meta_ads_gestao: true,
    meta_ads_comentarios_instagram: true,
  };
  const READY = {
    status: 'ready',
    account: { username: 'lojaexemplo' },
    comments: [],
    total: 0,
    next_cursor: null,
  };

  it('without numbers but with the ad read from Meta, keeps the empty notice and shows status, post and comments (#2335)', async () => {
    CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(answer(null));
    comentariosInstagram.listar.mockResolvedValue(READY);
    lerGestao.mockResolvedValue({
      name: 'Anúncio do post',
      status: 'PAUSED',
      effective_status: 'PAUSED',
      can_change: true,
      needs_login: false,
      post: { message: 'Texto do post', reactions: 0, comments: 1, shares: 0 },
    });
    flags.value = COMMENT_FLAGS;
    const wrapper = await mountDetail();

    expect(wrapper.find('[data-ad-detail-empty]').exists()).toBe(true);
    expect(
      wrapper.find('[data-ad-detail-gestao] [data-ad-status]').exists()
    ).toBe(true);
    // A confirmação de pausar e ativar diz o nome, que aqui vem da Meta.
    expect(wrapper.findComponent(MetaAdsAdStatus).props('adName')).toBe(
      'Anúncio do post'
    );
    expect(wrapper.find('[data-ad-post-message]').text()).toBe('Texto do post');
    expect(wrapper.find('[data-ad-comments]').exists()).toBe(true);
  });

  it('without numbers and without the ad read from Meta, shows only the empty notice (#2335)', async () => {
    CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(answer(null));
    lerGestao.mockResolvedValue(null);
    flags.value = COMMENT_FLAGS;
    const wrapper = await mountDetail();

    expect(wrapper.find('[data-ad-detail-empty]').exists()).toBe(true);
    expect(wrapper.find('[data-ad-detail-gestao]').exists()).toBe(false);
    expect(wrapper.find('[data-ad-comments]').exists()).toBe(false);
  });

  it('an ad without connection (no spend) shows no comments, unless Meta reads it live (#1960, #2335)', async () => {
    CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(
      answer({ ...AD, spend: null, people: [] })
    );
    comentariosInstagram.listar.mockResolvedValue(READY);
    lerGestao.mockResolvedValue(null);
    flags.value = COMMENT_FLAGS;
    const without = await mountDetail();
    expect(without.find('[data-ad-comments]').exists()).toBe(false);
    without.unmount();

    lerGestao.mockResolvedValue({
      status: 'ACTIVE',
      effective_status: 'ACTIVE',
    });
    const read = await mountDetail();
    expect(read.find('[data-ad-comments]').exists()).toBe(true);
  });

  // #4009: o cuidado leu esse comentário na Meta, e a pessoa tocou em "Responder ao comentário".
  describe('chegada por um comentário, sem a gestão e sem gasto', () => {
    const COMENTARIO = {
      id: 'c-1',
      text: 'Saudade de vocês!',
      author: { name: 'tia.lu', is_page: false },
      replies: [],
      created_time: '2026-12-22T10:00:00Z',
      hidden: false,
      private_reply: null,
      can_reply: true,
    };
    const LIDO = { ...READY, comments: [COMENTARIO], total: 1 };
    const semGasto = answer({ ...AD, spend: null, people: [] });

    beforeEach(() => {
      Element.prototype.scrollIntoView = vi.fn();
      rota.query = { comentario: 'c-1', rede: 'instagram', responder: '1' };
      flags.value = COMMENT_FLAGS;
      lerGestao.mockResolvedValue(null);
      comentariosInstagram.listar.mockResolvedValue(LIDO);
    });

    it.each([
      ['sem números no período', answer(null)],
      ['com números, sem o gasto', semGasto],
    ])('%s: abre no comentário da pessoa', async (_caso, painel) => {
      CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(painel);
      const wrapper = await mountDetail();

      expect(wrapper.find('[data-comment-id="c-1"]').exists()).toBe(true);
      expect(wrapper.find('[data-comment-id="c-1"] textarea').exists()).toBe(
        true
      );

      wrapper.unmount();
      rota.query = {};
      const semPedido = await mountDetail();
      expect(semPedido.find('[data-ad-comments]').exists()).toBe(false);
    });

    it('sem a chave dos comentários da rede, a chegada não os mostra', async () => {
      flags.value = { meta_ads_gestao: true };
      CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(answer(null));
      const wrapper = await mountDetail();

      expect(wrapper.find('[data-ad-comments]').exists()).toBe(false);
      expect(wrapper.find('[data-ad-detail-empty]').exists()).toBe(true);
    });

    it('a leitura dos comentários falhou: diz e deixa tentar de novo, sem largar a pessoa no topo do anúncio', async () => {
      CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(answer(null));
      comentariosInstagram.listar
        .mockRejectedValueOnce(new Error('rede'))
        .mockRejectedValueOnce(new Error('rede'));
      const wrapper = await mountDetail();

      expect(wrapper.find('[data-fase="falhou"]').exists()).toBe(true);
      expect(wrapper.find('[data-ia-find-back]').exists()).toBe(true);
      expect(wrapper.find('[data-ad-detail-titulo]').exists()).toBe(true);
      expect(wrapper.find('[data-ad-comments-error]').exists()).toBe(false);

      await wrapper.find('[data-ia-find-more]').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-comment-id="c-1"]').exists()).toBe(true);
    });

    it.each([
      ['sem números no período', answer(null)],
      ['com números, sem o gasto', semGasto],
    ])(
      '%s: trocar o período não apaga a resposta que a pessoa escreve (#4051)',
      async (_caso, painel) => {
        CrmMetaAdsConnectionAPI.panelAd.mockResolvedValue(painel);
        const wrapper = await mountDetail();
        const caixa = () => wrapper.find('[data-comment-id="c-1"] textarea');
        await caixa().setValue('Também estou com saudade!');

        await wrapper.setProps({ period: '30d' });
        expect(caixa().element.value).toBe('Também estou com saudade!');
        await flushPromises();

        expect(CrmMetaAdsConnectionAPI.panelAd).toHaveBeenLastCalledWith(
          '1',
          '30d'
        );
        expect(caixa().element.value).toBe('Também estou com saudade!');

        // A releitura dos números que falha também não.
        CrmMetaAdsConnectionAPI.panelAd.mockRejectedValue(new Error('rede'));
        await wrapper.setProps({ period: '90d' });
        await flushPromises();
        expect(wrapper.find('[data-ad-detail-error]').exists()).toBe(false);
        expect(caixa().element.value).toBe('Também estou com saudade!');
      }
    );
  });

  it('without the meta_ads_gestao flag, asks nothing about the ad and shows no status or post (#2161)', async () => {
    const wrapper = await mountDetail();

    expect(lerGestao).not.toHaveBeenCalled();
    expect(wrapper.find('[data-ad-status]').exists()).toBe(false);
    expect(wrapper.find('[data-ad-post]').exists()).toBe(false);
  });

  it('with the flag, shows the status in the hero and the Page post under the image (#2161)', async () => {
    flags.value = { meta_ads_gestao: true };
    lerGestao.mockResolvedValue({
      status: 'ACTIVE',
      effective_status: 'ACTIVE',
      can_change: true,
      needs_login: false,
      post: { message: 'Texto do post', reactions: 3, comments: 1, shares: 0 },
    });
    const wrapper = await mountDetail();

    expect(lerGestao).toHaveBeenCalledWith('1');
    expect(
      wrapper.find('[data-ad-detail-hero] [data-ad-status]').exists()
    ).toBe(true);
    expect(wrapper.find('[data-ad-post-message]').text()).toBe('Texto do post');
  });

  it('without the meta_ads_criar flag, reads no budget and shows no budget card (#2198)', async () => {
    flags.value = { meta_ads_gestao: true };
    lerGestao.mockResolvedValue({
      status: 'PAUSED',
      effective_status: 'PAUSED',
      can_change: true,
    });
    const wrapper = await mountDetail();

    expect(CrmMetaAdsConnectionAPI.adBudget).not.toHaveBeenCalled();
    expect(wrapper.find('[data-ad-budget]').exists()).toBe(false);
    expect(wrapper.find('[data-ad-status-toggle]').exists()).toBe(true);
  });

  it('with meta_ads_criar, shows the budget and dates of the ad (#2198)', async () => {
    flags.value = { meta_ads_criar: true };
    CrmMetaAdsConnectionAPI.adBudget.mockResolvedValue({
      data: {
        budget: {
          level: 'adset',
          object_name: 'Público',
          kind: 'daily',
          amount: 30,
          currency: 'BRL',
          start_time: '2026-10-01T09:00:00-0300',
          end_time: null,
          ads_count: 1,
          active_ads_count: 0,
          min_daily: 6,
          max_daily: 500,
          can_change: true,
        },
      },
    });
    const wrapper = await mountDetail();

    expect(CrmMetaAdsConnectionAPI.adBudget).toHaveBeenCalledWith('1');
    expect(wrapper.find('[data-ad-budget]').exists()).toBe(true);
  });

  it('a failed budget read keeps "Activate" from guessing and offers to try again (#2198)', async () => {
    flags.value = { meta_ads_gestao: true, meta_ads_criar: true };
    lerGestao.mockResolvedValue({
      status: 'PAUSED',
      effective_status: 'PAUSED',
      can_change: true,
    });
    CrmMetaAdsConnectionAPI.adBudget.mockRejectedValue({
      response: { status: 422, data: { error: 'meta_unavailable' } },
    });
    const wrapper = await mountDetail();

    expect(wrapper.find('[data-ad-budget]').exists()).toBe(false);
    expect(wrapper.find('[data-ad-status-toggle]').exists()).toBe(false);
    expect(wrapper.find('[data-ad-status-budget-failed]').exists()).toBe(true);

    await wrapper.find('[data-ad-status-budget-retry]').trigger('click');
    await flushPromises();
    expect(CrmMetaAdsConnectionAPI.adBudget).toHaveBeenCalledTimes(2);
  });

  // #2778, opção (a) do Rodrigo: "Cuidar do anúncio" só nos anúncios criados pelo Chat2You; nos outros, uma linha.
  describe('cuidar do anúncio (#2778)', () => {
    const BUDGET = {
      level: 'adset',
      object_name: 'Público',
      kind: 'daily',
      amount: '30.00',
      currency: 'BRL',
      start_time: '2026-10-01T09:00:00-0300',
      end_time: null,
      ads_count: 1,
      active_ads_count: 1,
      min_daily: 6,
      max_daily: 500,
      can_change: true,
    };
    const gestaoWith = extra => ({
      status: 'ACTIVE',
      effective_status: 'ACTIVE',
      can_change: true,
      ...extra,
    });

    beforeEach(() => {
      flags.value = { meta_ads_gestao: true, meta_ads_criar: true };
      CrmMetaAdsConnectionAPI.adBudget.mockResolvedValue({
        data: { budget: BUDGET },
      });
    });

    it('created here: shows the card and not the Ads Manager line', async () => {
      lerGestao.mockResolvedValue(
        gestaoWith({ created_here: true, creative_kind: 'image' })
      );
      const wrapper = await mountDetail();

      expect(wrapper.find('[data-ad-care]').exists()).toBe(true);
      expect(wrapper.find('[data-ad-care-outside]').exists()).toBe(false);
    });

    it('created elsewhere: no card, a line pointing to the Ads Manager', async () => {
      const url =
        'https://adsmanager.facebook.com/adsmanager/manage/ads?act=1&selected_ad_ids=1';
      lerGestao.mockResolvedValue(
        gestaoWith({ created_here: false, ads_manager_url: url })
      );
      const wrapper = await mountDetail();

      expect(wrapper.find('[data-ad-care]').exists()).toBe(false);
      expect(wrapper.find('[data-ad-care-outside]').text()).toContain(
        'CRM_KANBAN.META_ADS_HUB.GESTAO.CARE.OUTSIDE'
      );
      const link = wrapper.find('[data-ad-care-outside-link]');
      expect(link.attributes()).toMatchObject({
        href: url,
        target: '_blank',
        rel: 'noopener noreferrer',
      });
    });

    it('without meta_ads_manage: neither the card nor the line', async () => {
      negadas.add('meta_ads_manage');
      lerGestao.mockResolvedValue(gestaoWith({ created_here: true }));
      const wrapper = await mountDetail();
      negadas.delete('meta_ads_manage');

      expect(wrapper.find('[data-ad-care]').exists()).toBe(false);
      expect(wrapper.find('[data-ad-care-outside]').exists()).toBe(false);
    });
  });
});
