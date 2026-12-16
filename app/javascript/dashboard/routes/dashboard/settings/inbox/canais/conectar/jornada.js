// #3651 — a jornada de conectar o WhatsApp, depois da escolha do canal: Conectar, Quem atende e Pronto. O WhatsApp do
// celular (PR 1) e o oficial (PR 2) têm cada um a sua flag, que decide entre a jornada e as telas de sempre; Quem atende e
// Pronto servem aos dois. Lê a conta pelo número da rota: no F5, antes de a conta chegar, dá falso.
import { computed } from 'vue';
import { useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { INBOX_TYPES } from 'dashboard/helper/inbox';

export const FLAG_DO_CELULAR = FEATURE_FLAGS.CONECTAR_WHATSAPP_NOVO;
export const FLAG_DO_OFICIAL = FEATURE_FLAGS.CONECTAR_WHATSAPP_OFICIAL_NOVO;
// #3793 PR 5: o e-mail entra na mesma jornada, com a flag dele.
export const FLAG_DO_EMAIL = FEATURE_FLAGS.CONECTAR_EMAIL_NOVO;
// #3910: o chat do site, com a flag dele.
export const FLAG_DO_SITE = FEATURE_FLAGS.CONECTAR_SITE_NOVO;
// #3911: o Instagram e o Messenger do Facebook, cada um com a sua flag.
export const FLAG_DO_INSTAGRAM = FEATURE_FLAGS.CONECTAR_META_NOVO;
export const FLAG_DO_FACEBOOK = FEATURE_FLAGS.CONECTAR_FACEBOOK_NOVO;

export const ROTAS = {
  CONECTAR: 'settings_inboxes_conectar',
  QUEM: 'settings_inboxes_quem_atende',
  PRONTO: 'settings_inboxes_pronto',
};
const DA_JORNADA = Object.values(ROTAS);

// #3910: a flag de cada canal que tem jornada, pela chave do canal na escolha (o `sub_page` da rota
// `settings_inboxes_page_channel`, a mesma do catálogo do Adicionar canal). Canal novo na jornada: uma linha aqui e uma
// em `chaveDoCanal`.
export const FLAG_POR_CANAL = {
  whatsapp_api: FLAG_DO_CELULAR,
  whatsapp: FLAG_DO_OFICIAL,
  email: FLAG_DO_EMAIL,
  website: FLAG_DO_SITE,
  instagram: FLAG_DO_INSTAGRAM,
  facebook: FLAG_DO_FACEBOOK,
};

// As flags que abrem a jornada nesta rota: Quem atende e Pronto são de todos os canais da jornada.
const flagsDaRota = rota => {
  if (DA_JORNADA.includes(rota.name)) return Object.values(FLAG_POR_CANAL);
  const doFormulario =
    rota.name === 'settings_inboxes_page_channel' &&
    FLAG_POR_CANAL[rota.params?.sub_page];
  return doFormulario ? [doFormulario] : [];
};

// As telas que trazem o próprio topo (o herói com os três passos), sem o cabeçalho e o trilho antigos em volta.
export const ehRotaDaJornada = rota => flagsDaRota(rota).length > 0;
// `ligada` diz se a flag está ligada na conta.
export const jornadaLigadaNaRota = (rota, ligada) =>
  flagsDaRota(rota).some(ligada);

// #3793 PR 5: o canal de e-mail.
export const ehEmail = caixa => caixa?.channel_type === INBOX_TYPES.EMAIL;

// O WhatsApp oficial: o da Meta (pelo Facebook ou com os dados à mão) e o da Twilio.
export const ehDoOficial = caixa =>
  caixa?.channel_type === INBOX_TYPES.WHATSAPP ||
  (caixa?.channel_type === INBOX_TYPES.TWILIO && caixa?.medium === 'whatsapp');

// #3910: o chat do site.
export const ehSite = caixa => caixa?.channel_type === INBOX_TYPES.WEB;

// #3911: o canal do Instagram.
export const ehInstagram = caixa =>
  caixa?.channel_type === INBOX_TYPES.INSTAGRAM;

// #3911: o canal do Messenger, um por Página do Facebook.
export const ehFacebook = caixa => caixa?.channel_type === INBOX_TYPES.FB;

// #3910: a chave do canal (a de `FLAG_POR_CANAL`) de um canal que já existe. O que não é e-mail, site, Instagram,
// Facebook nem WhatsApp oficial é o WhatsApp do celular, como antes do mapa.
export const chaveDoCanal = caixa => {
  if (ehEmail(caixa)) return 'email';
  if (ehSite(caixa)) return 'website';
  if (ehInstagram(caixa)) return 'instagram';
  if (ehFacebook(caixa)) return 'facebook';
  return ehDoOficial(caixa) ? 'whatsapp' : 'whatsapp_api';
};

export const useFlagLigada = () => {
  const route = useRoute();
  const ligadaNaConta = useMapGetter('accounts/isFeatureEnabledonAccount');
  return flag => !!ligadaNaConta.value(Number(route.params.accountId), flag);
};

export const useConectarWhatsappNovo = (flag = FLAG_DO_CELULAR) => {
  const ligada = useFlagLigada();
  return computed(() => ligada(flag));
};

export const useJornadaNaRota = () => {
  const route = useRoute();
  const ligada = useFlagLigada();
  return computed(() => jornadaLigadaNaRota(route, ligada));
};

// O endereço de um passo da jornada: leva o canal e a escolha da IA de uma tela para a outra. O painel não lê do canal
// se quem responde é um agente de IA, então a escolha feita no começo segue no endereço.
// #3910: o que aconteceu com o código do chat do site (`site`: 'whatsapp', 'email', 'copiado' ou 'visto', quando a pessoa
// diz que vê o botão) também segue até o Pronto, que não pede de novo o que ela já fez.
export const rotaDoPasso = (rota, nome, inboxId = rota.params.inbox_id) => ({
  name: nome,
  params: { accountId: rota.params.accountId, inbox_id: inboxId },
  query: {
    ...(rota.query.ia === '1' ? { ia: '1' } : {}),
    ...(rota.query.site ? { site: rota.query.site } : {}),
  },
});
