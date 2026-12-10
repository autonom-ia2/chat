// #3649 — os canais que dá para ligar na tela "Adicionar canal", em três grupos: o WhatsApp (do celular e oficial, lado a
// lado), os quatro de todo dia (Instagram, Messenger, e-mail e chat do site) e os outros, recolhidos. Cada canal diz se está
// liberado nesta conta, com as mesmas regras da escolha de sempre (`components/widgets/ChannelItem.vue`): a função da conta
// ligada e, para Facebook, Instagram e TikTok, o aplicativo configurado na instalação.
// `chave` é o `sub_page` da rota `settings_inboxes_page_channel`: o formulário de cada canal não muda.
import { INBOX_TYPES, ehWhatsappDoCelular } from 'dashboard/helper/inbox';

export const GRUPOS = {
  WHATSAPP: 'whatsapp',
  PRINCIPAIS: 'principais',
  OUTROS: 'outros',
};

// O logo vem do `LogoDoCanal`, igual ao da lista de Canais: uma caixa de mentira com o tipo do canal basta para ele achar o
// logo colorido da marca. Sem logo de marca, `icone` põe o símbolo cinza.
const CANAIS = [
  {
    chave: 'whatsapp_api',
    grupo: GRUPOS.WHATSAPP,
    caixa: { channel_type: INBOX_TYPES.WHATSAPP },
    pontos: [
      { chave: 'RAPIDO', bom: true },
      { chave: 'NO_CELULAR', bom: true },
      { chave: 'SEM_CUSTO', bom: true },
    ],
  },
  {
    chave: 'whatsapp',
    grupo: GRUPOS.WHATSAPP,
    caixa: { channel_type: INBOX_TYPES.WHATSAPP },
    // Direto ao WhatsApp da Meta: a escolha entre Meta e Twilio fica em "Outros canais".
    query: { provider: 'whatsapp' },
    pontos: [
      { chave: 'MUITA_GENTE', bom: true },
      { chave: 'META_COBRA', bom: false },
      { chave: 'CONTA_DA_EMPRESA', bom: false },
    ],
  },
  {
    chave: 'instagram',
    grupo: GRUPOS.PRINCIPAIS,
    caixa: { channel_type: INBOX_TYPES.INSTAGRAM },
  },
  {
    chave: 'facebook',
    grupo: GRUPOS.PRINCIPAIS,
    caixa: { channel_type: INBOX_TYPES.FB },
  },
  {
    chave: 'email',
    grupo: GRUPOS.PRINCIPAIS,
    caixa: { channel_type: INBOX_TYPES.EMAIL },
  },
  {
    chave: 'website',
    grupo: GRUPOS.PRINCIPAIS,
    caixa: { channel_type: INBOX_TYPES.WEB },
    icone: 'i-lucide-message-circle-more',
  },
  {
    chave: 'telegram',
    grupo: GRUPOS.OUTROS,
    caixa: { channel_type: INBOX_TYPES.TELEGRAM },
  },
  {
    chave: 'line',
    grupo: GRUPOS.OUTROS,
    caixa: { channel_type: INBOX_TYPES.LINE },
  },
  {
    chave: 'tiktok',
    grupo: GRUPOS.OUTROS,
    caixa: { channel_type: INBOX_TYPES.TIKTOK },
    // Só aparece na instalação que tem o aplicativo do TikTok, como na escolha de sempre.
    soComApp: 'tiktokAppId',
  },
  {
    chave: 'sms',
    grupo: GRUPOS.OUTROS,
    caixa: { channel_type: INBOX_TYPES.SMS },
    icone: 'i-lucide-message-square-text',
  },
  {
    chave: 'voice',
    grupo: GRUPOS.OUTROS,
    caixa: { channel_type: INBOX_TYPES.SMS },
    icone: 'i-lucide-phone',
  },
  {
    chave: 'whatsapp_call',
    grupo: GRUPOS.OUTROS,
    caixa: { channel_type: INBOX_TYPES.WHATSAPP },
  },
  {
    // O WhatsApp por outro provedor (Twilio): a tela de sempre, que pergunta Meta ou Twilio.
    chave: 'whatsapp',
    id: 'whatsapp_provedor',
    grupo: GRUPOS.OUTROS,
    caixa: { channel_type: INBOX_TYPES.WHATSAPP },
  },
  {
    chave: 'api',
    grupo: GRUPOS.OUTROS,
    caixa: { channel_type: INBOX_TYPES.API },
    icone: 'i-lucide-plug',
  },
];

// As mesmas regras do `ChannelItem.isActive`. A conta ainda sem as funções carregadas não esconde nada: o formulário do
// canal é quem diz o resto.
const liberadoNaConta = (chave, funcoes, config) => {
  if (!funcoes || Object.keys(funcoes).length === 0) return true;
  switch (chave) {
    case 'website':
      return !!funcoes.channel_website;
    case 'email':
      return !!funcoes.channel_email;
    case 'facebook':
      return !!funcoes.channel_facebook && !!config.fbAppId;
    case 'instagram':
      return !!funcoes.channel_instagram && !!config.instagramAppId;
    case 'tiktok':
      return !!funcoes.channel_tiktok && !!config.tiktokAppId;
    case 'voice':
    case 'whatsapp_call':
      return !!funcoes.channel_voice;
    default:
      return true;
  }
};

// `nomeDaApi`: o nome que a instalação dá ao canal API (`apiChannelName`), como na escolha de sempre.
export const catalogoDeCanais = ({
  funcoes = {},
  config = {},
  nomeDaApi = '',
} = {}) =>
  CANAIS.filter(canal => !canal.soComApp || config[canal.soComApp]).map(
    canal => ({
      ...canal,
      id: canal.id || canal.chave,
      titulo: canal.chave === 'api' && nomeDaApi ? nomeDaApi : '',
      liberado: liberadoNaConta(canal.chave, funcoes, config),
    })
  );

const temWhatsapp = caixa =>
  caixa?.channel_type === INBOX_TYPES.WHATSAPP ||
  ehWhatsappDoCelular(caixa) ||
  (caixa?.channel_type === INBOX_TYPES.TWILIO && caixa?.medium === 'whatsapp');

// O "Comece por aqui": o primeiro canal que falta à conta, nesta ordem. Quem já tem os três não vê sugestão.
const ORDEM_DA_SUGESTAO = [
  { id: 'whatsapp_api', jaTem: temWhatsapp },
  {
    id: 'instagram',
    jaTem: caixa => caixa?.channel_type === INBOX_TYPES.INSTAGRAM,
  },
  { id: 'website', jaTem: caixa => caixa?.channel_type === INBOX_TYPES.WEB },
];

export const canalQueFalta = (caixas, catalogo) => {
  const sugestao = ORDEM_DA_SUGESTAO.find(
    ({ id, jaTem }) =>
      !(caixas || []).some(jaTem) &&
      catalogo.some(canal => canal.id === id && canal.liberado)
  );
  return sugestao ? catalogo.find(canal => canal.id === sugestao.id) : null;
};
