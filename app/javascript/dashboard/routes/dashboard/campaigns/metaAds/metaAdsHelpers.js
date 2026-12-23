// Anúncios da Meta (#1047): formatos e códigos de erro compartilhados pelas etapas.

const RELATIVE_UNITS = [
  { unit: 'year', seconds: 365 * 24 * 60 * 60 },
  { unit: 'month', seconds: 30 * 24 * 60 * 60 },
  { unit: 'day', seconds: 24 * 60 * 60 },
  { unit: 'hour', seconds: 60 * 60 },
  { unit: 'minute', seconds: 60 },
  { unit: 'second', seconds: 1 },
];

export const intlLocale = locale => (locale || 'en').replace('_', '-');

// Períodos do painel (#2011), com os nomes que o servidor entende (Crm::MetaAds::Panel::Period): os botões e os do
// "Mais períodos".
export const ROLLING_PERIODS = ['7d', '30d', '90d'];
export const MORE_PERIODS = ['this_month', 'last_month', 'all'];
export const DEFAULT_PERIOD = '30d';
// Dias do período móvel ("30d" → 30); os outros não têm número fixo.
export const rollingDays = period => Number.parseInt(period, 10) || null;

// "22 de set. – 21 de out.", no idioma da tela, a partir das datas do servidor (AAAA-MM-DD, dias do fuso da conta);
// com o ano quando o período passa deste ano. Vazio sem as duas datas.
export const periodRange = (from, to, locale) => {
  if (!from || !to) return '';
  const start = new Date(`${from}T00:00:00Z`);
  const end = new Date(`${to}T00:00:00Z`);
  const thisYear = new Date().getUTCFullYear();
  const withYear = [start, end].some(
    date => date.getUTCFullYear() !== thisYear
  );
  return new Intl.DateTimeFormat(intlLocale(locale), {
    day: 'numeric',
    month: 'short',
    ...(withYear ? { year: 'numeric' } : {}),
    timeZone: 'UTC',
  }).formatRange(start, end);
};

// Código do site (Pixel) usado mais recentemente; undefined com a lista vazia.
export const latestPixel = list =>
  [...list].sort((a, b) =>
    String(b.last_fired_time || '').localeCompare(
      String(a.last_fired_time || '')
    )
  )[0];

// "há 2 horas", do próprio timestamp; null quando não há data válida.
export const relativeTime = (value, locale, style = 'long') => {
  const date = new Date(value || '');
  if (!value || Number.isNaN(date.getTime())) return null;

  const seconds = (date.getTime() - Date.now()) / 1000;
  const { unit, seconds: size } =
    RELATIVE_UNITS.find(item => Math.abs(seconds) >= item.seconds) ||
    RELATIVE_UNITS.at(-1);
  return new Intl.RelativeTimeFormat(intlLocale(locale), {
    numeric: 'auto',
    style,
  }).format(Math.round(seconds / size), unit);
};

// "16:52", hora local do aviso; null quando não há data válida.
export const clockTime = (value, locale) => {
  const date = new Date(value || '');
  if (!value || Number.isNaN(date.getTime())) return null;

  return date.toLocaleTimeString(intlLocale(locale), {
    hour: '2-digit',
    minute: '2-digit',
  });
};

export const money = (value, currency, locale) => {
  if (value === null || value === undefined) return null;
  return new Intl.NumberFormat(intlLocale(locale), {
    style: 'currency',
    currency: currency || 'BRL',
    maximumFractionDigits: 0,
  }).format(Number(value));
};

// Códigos que a API devolve em `error` (docs/crm/anuncios-meta-f1.md).
const ERROR_KEYS = {
  platform_unavailable: 'PLATFORM_UNAVAILABLE',
  no_portfolio: 'NO_PORTFOLIO',
  token_missing: 'TOKEN_MISSING',
  not_shared: 'NOT_SHARED',
  platform_access_pending: 'PLATFORM_ACCESS_PENDING',
  not_your_portfolio: 'NOT_YOUR_PORTFOLIO',
  ad_account_in_use: 'AD_ACCOUNT_IN_USE',
  pixel_not_found: 'PIXEL_NOT_FOUND',
  no_access: 'NO_ACCESS',
  meta_unavailable: 'META_UNAVAILABLE',
  token_invalid: 'TOKEN_INVALID',
  invalid_ad_account: 'INVALID_AD_ACCOUNT',
  not_connected: 'NOT_CONNECTED',
  login_failed: 'LOGIN_FAILED',
  login_unavailable: 'LOGIN_UNAVAILABLE',
  missing_ads_read: 'MISSING_ADS_READ',
  no_ad_account: 'NO_AD_ACCOUNT',
  invalid_token: 'TOKEN_INVALID',
};

export const errorMessageKey = error => {
  const code = error?.response?.data?.error;
  return `CRM_KANBAN.META_ADS_HUB.ERRORS.${ERROR_KEYS[code] || 'GENERIC'}`;
};

// Etapa em que a conexão está: 1 conectar, 2 conta, 3 destinos, 4 vendas, 5 tudo pronto.
export const currentStep = connection => {
  if (!connection?.configured) return 1;
  if (!connection.verified_at || !connection.ad_account) return 2;
  const destinations = connection.destinations || {};
  if (!destinations.whatsapp && !destinations.site) return 3;
  if (!connection.sales_signal?.enabled) return 4;
  return 5;
};

// Dinheiro com centavos só quando há centavos ("R$ 163,51", "R$ 842"), como no painel (#1088).
export const amount = (value, currency, locale) =>
  new Intl.NumberFormat(intlLocale(locale), {
    style: 'currency',
    currency: currency || 'BRL',
    minimumFractionDigits: Number.isInteger(Number(value)) ? 0 : 2,
    maximumFractionDigits: 2,
  }).format(Number(value || 0));

// Duração para leigo (#1110, F5, §5.3), sempre arredondada para baixo: "menos de 1 min", "6 min", "1 h 20 min",
// "2 dias". A partir de 48 h vira dias, como no servidor (Advisor::Format). null sem número.
const MINUTE = 60;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;
const DAYS_FROM = 48 * HOUR;
const DURATION = 'CRM_KANBAN.META_ADS_HUB.PANEL.DURATION';

export const duration = (seconds, t) => {
  if (seconds === null || seconds === undefined || seconds === '') return null;
  const value = Math.max(0, Math.floor(Number(seconds)));
  if (Number.isNaN(value)) return null;
  if (value < MINUTE) return t(`${DURATION}.SECONDS`);
  if (value < HOUR) {
    return t(`${DURATION}.MINUTES`, { n: Math.floor(value / MINUTE) });
  }
  if (value < DAYS_FROM) {
    const hours = t(`${DURATION}.HOURS`, { n: Math.floor(value / HOUR) });
    const minutes = Math.floor((value % HOUR) / MINUTE);
    return minutes
      ? `${hours} ${t(`${DURATION}.MINUTES`, { n: minutes })}`
      : hours;
  }
  const days = Math.floor(value / DAY);
  return t(`${DURATION}.DAYS`, { n: days }, days);
};

// O tipo de cada fato das ações do consultor (#1110, F5, tabela §2): o mesmo Advisor::Format::TYPES do servidor,
// para a regra na tela sair com os mesmos números que o WhatsApp. Dinheiro em unidade, porcentagem em fração.
export const FACT_TYPES = {
  count: 'count',
  value: 'money',
  days: 'days',
  ad_name: 'text',
  median_seconds: 'duration',
  answered: 'count',
  unanswered: 'count',
  target_seconds: 'duration',
  window_days: 'days',
  conversations: 'count',
  unknown: 'count',
  identified_pct: 'percent',
  sales: 'count',
  spend: 'money',
  cost_per_sale: 'money',
  target_cost_per_sale: 'money',
  ctr_drop_pct: 'percent',
  frequency_7d: 'decimal1',
  max_increase_pct: 'percent',
  weeks: 'count',
  cooldown_days: 'days',
  cpm_change_pct: 'percent',
  cpm_recent: 'money',
  cpm_baseline: 'money',
  missing_conversations: 'count',
};

const numberIn = (locale, options) =>
  new Intl.NumberFormat(intlLocale(locale), options);

// Um fato já formatado pelo tipo; null sem valor ou sem tipo (o texto da regra mostra o que tiver).
export const formatFact = (key, raw, { t, currency, locale }) => {
  const type = FACT_TYPES[key];
  if (!type || raw === null || raw === undefined || raw === '') return null;
  switch (type) {
    case 'money':
      return amount(raw, currency, locale);
    case 'count':
    case 'days':
      return numberIn(locale, { maximumFractionDigits: 0 }).format(
        Math.round(Number(raw))
      );
    case 'percent':
      return numberIn(locale, {
        style: 'percent',
        maximumFractionDigits: 0,
      }).format(Number(raw));
    case 'decimal1':
      return numberIn(locale, {
        minimumFractionDigits: 1,
        maximumFractionDigits: 1,
      }).format(Number(raw));
    case 'duration':
      return duration(raw, t);
    default:
      return String(raw);
  }
};

// Veredito de cada anúncio (#1088): fundo claro do tom com texto escuro do mesmo tom. Os dois mudam juntos
// no tema escuro, então o contraste se mantém. Usado no cartão do painel e no anúncio por dentro.
export const VERDICT_CLASSES = {
  up: 'bg-n-teal-3 text-n-teal-11',
  keep: 'bg-n-blue-3 text-n-blue-11',
  signal: 'bg-n-amber-3 text-n-amber-11',
  review: 'bg-n-ruby-3 text-n-ruby-11',
  early: 'bg-n-alpha-2 text-n-slate-11',
};

// Sem a imagem do anúncio, cada um ganha uma cor, para não virarem cartões iguais. Cores fixas e escuras (o
// nome vai em branco por cima): as do tema clareiam no modo escuro. A cor sai do ID do anúncio, não da posição
// na lista: o cartão e o anúncio por dentro mostram a mesma cor, e ela não muda quando a ordem muda.
const THUMBS = [
  'from-[#2563EB] to-[#0D2344]',
  'from-[#B45309] to-[#78350F]',
  'from-[#0F766E] to-[#134E4A]',
  'from-[#4F46E5] to-[#312E81]',
];

export const thumbClass = adId => {
  const sum = [...String(adId ?? '')].reduce(
    (total, char) => total + char.charCodeAt(0),
    0
  );
  return THUMBS[sum % THUMBS.length];
};

// Foto do anúncio (#1960): primeiro a guardada do clique no WhatsApp, que não vence; depois a da Meta, que vence
// em poucos dias. `failed` são os endereços que já não abriram: sem nenhum que abra, o quadro de reserva.
export const adImage = (ad, failed = []) =>
  [ad?.image_url, ad?.thumbnail_url].find(
    url => url && !failed.includes(url)
  ) || null;

// O que a Meta mede em cada destino do anúncio que não abre conversa (#2521; Crm::MetaAds::Panel::AdResults). Ela não
// manda "visitas ao perfil": o anúncio de perfil fica com cliques e engajamento. Leads só aparecem no formulário ou
// quando houve algum (site com Pixel). A lista e o anúncio por dentro mostram os mesmos números.
const OTHER_STAT_KEYS = {
  profile: ['PROFILE', 'ENGAGEMENT', 'SHOWN'],
  post: ['ENGAGEMENT', 'COMMENTS', 'SHOWN'],
  lead_form: ['LEADS', 'CLICKS', 'SHOWN'],
  website: ['CLICKS', 'LEADS', 'SHOWN'],
};
const OTHER_STAT_FIELDS = {
  CLICKS: 'link_clicks',
  PROFILE: 'link_clicks',
  ENGAGEMENT: 'post_engagement',
  COMMENTS: 'comments',
  LEADS: 'leads',
  SHOWN: 'impressions',
};
// As conversas do privado de um comentário (#2521) vêm primeiro, só quando houve: são o resultado em conversa de um
// anúncio que não abre conversa, fora do custo por conversa.
export const otherAdStats = ad => [
  ...(ad.private_conversations
    ? [{ key: 'PRIVATE', value: ad.private_conversations }]
    : []),
  ...(OTHER_STAT_KEYS[ad.destination] || ['CLICKS', 'SHOWN'])
    .filter(
      key => key !== 'LEADS' || ad.destination === 'lead_form' || ad.leads
    )
    .map(key => ({ key, value: ad[OTHER_STAT_FIELDS[key]] || 0 })),
];

// O número do cartão de um anúncio que não abre conversa, na lista única do painel (#2621): um só, o do objetivo dele.
// Perfil: a Meta não manda "visitas ao perfil" nas ações do anúncio (Panel::AdResults); o número oficial mais perto é
// o clique (`link_clicks`), que no anúncio de perfil é o toque que leva ao perfil. Chave em PANEL.AD_RESULT.
const RESULT_BY_DESTINATION = {
  profile: ['PROFILE', 'link_clicks'],
  website: ['WEBSITE', 'link_clicks'],
  lead_form: ['LEADS', 'leads'],
  post: ['ENGAGEMENT', 'post_engagement'],
  reach: ['SHOWN', 'impressions'],
};
export const resultadoDoAnuncio = ad => {
  const [key, field] = RESULT_BY_DESTINATION[ad.destination] || [
    'CLICKS',
    'link_clicks',
  ];
  return { key, value: ad[field] || 0 };
};

// Chave do texto do destino (PANEL.OTHER_ADS.DESTINATIONS): profile, post, lead_form, website, app, reach ou other.
export const destinationKey = ad =>
  `CRM_KANBAN.META_ADS_HUB.PANEL.OTHER_ADS.DESTINATIONS.${(ad.destination || 'other').toUpperCase()}`;
