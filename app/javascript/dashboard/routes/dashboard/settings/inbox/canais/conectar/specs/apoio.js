// #3651 — o que os testes da jornada de conectar têm em comum: os textos de verdade (pt_BR), a loja e o link do roteador.
import { createStore } from 'vuex';
import canais from 'dashboard/i18n/locale/pt_BR/canaisDeAtendimento.json';
import email from 'dashboard/i18n/locale/pt_BR/conectarEmail.json';
import meta from 'dashboard/i18n/locale/pt_BR/conectarMeta.json';

const ptBR = { ...canais, ...email, ...meta };

export const traduzir = (chave, valores = {}) => {
  const achado = chave.split('.').reduce((no, parte) => no?.[parte], ptBR);
  if (typeof achado !== 'string') return chave;
  return Object.entries(valores).reduce(
    (resultado, [nome, valor]) => resultado.split(`{${nome}}`).join(valor),
    achado
  );
};

export const RouterLink = {
  props: ['to'],
  template: '<a :data-to="JSON.stringify(to)"><slot /></a>',
};
export const destino = elemento => JSON.parse(elemento.attributes('data-to'));

export const CANAL = {
  id: 42,
  name: 'Vendas',
  channel_type: 'Channel::Api',
  waha_provider: true,
  waha_phone_number: '+5511900000001',
};
export const EU = { id: 1, name: 'Ana Souza', role: 'administrator' };

// `estado` é lido a cada consulta: o teste muda a conta, os canais e a equipe sem montar outra loja.
export const criarLoja = (estado, acoes = {}) =>
  createStore({
    getters: {
      'accounts/isFeatureEnabledonAccount': () => (conta, nome) =>
        conta === 7 &&
        ((nome === 'conectar_whatsapp_novo' && estado.flag) ||
          (nome === 'conectar_whatsapp_oficial_novo' && !!estado.flagOficial) ||
          (nome === 'conectar_email_novo' && !!estado.flagEmail) ||
          (nome === 'conectar_site_novo' && !!estado.flagSite) ||
          (nome === 'conectar_meta_novo' && !!estado.flagMeta) ||
          (nome === 'conectar_facebook_novo' && !!estado.flagFacebook)),
      'accounts/getAccount': () => id =>
        id === 7 && estado.contaCarregada !== false
          ? { id: 7, name: 'Loja', features: {} }
          : {},
      'inboxes/getInbox': () => id =>
        (estado.caixas || []).find(caixa => caixa.id === Number(id)) || {},
      'inboxes/getInboxes': () => estado.caixas || [],
      'agents/getAgents': () => estado.equipe || [EU],
      'globalConfig/get': () => ({
        whatsappConnectionHelpEmail: estado.endereco || '',
      }),
      getCurrentUser: () => EU,
      getCurrentRole: () => estado.papel || 'administrator',
    },
    actions: {
      'inboxes/get': () => true,
      'agents/get': () => true,
      'accounts/get': () => {},
      ...acoes,
    },
  });

export const global = (loja, stubs = {}) => ({
  plugins: [loja],
  mocks: { $t: traduzir },
  stubs: {
    RouterLink,
    LogoDoCanal: true,
    NumeroComBandeira: {
      props: ['texto'],
      template: '<span>{{ texto }}</span>',
    },
    ...stubs,
  },
});
