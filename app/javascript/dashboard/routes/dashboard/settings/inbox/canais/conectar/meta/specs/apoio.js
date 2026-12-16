// #3911 — o que os testes da jornada do Instagram e do Facebook têm em comum: os textos de verdade (pt_BR), a loja com as flags da
// conta e os componentes que só mostram o que receberam.
import { h } from 'vue';
import { createStore } from 'vuex';
import canais from 'dashboard/i18n/locale/pt_BR/canaisDeAtendimento.json';
import meta from 'dashboard/i18n/locale/pt_BR/conectarMeta.json';

const ptBR = { ...canais, ...meta };

export const traduzir = (chave, valores = {}) => {
  const achado = chave.split('.').reduce((no, parte) => no?.[parte], ptBR);
  if (typeof achado !== 'string') return chave;
  return Object.entries(valores).reduce(
    (resultado, [nome, valor]) => resultado.split(`{${nome}}`).join(valor),
    achado
  );
};

// O `I18nT` de mentira: o texto com os pedaços em negrito no lugar de cada {nome}.
const pedacos = texto => {
  const partes = [];
  let resto = texto;
  while (resto.includes('{')) {
    const abre = resto.indexOf('{');
    const fecha = resto.indexOf('}', abre);
    partes.push(resto.slice(0, abre), { nome: resto.slice(abre + 1, fecha) });
    resto = resto.slice(fecha + 1);
  }
  return [...partes, resto];
};
export const I18nT = {
  props: ['keypath', 'tag'],
  setup(props, { slots }) {
    return () =>
      h(
        props.tag || 'span',
        pedacos(traduzir(props.keypath)).map(parte =>
          typeof parte === 'string' ? parte : slots[parte.nome]?.()
        )
      );
  },
};

export const RouterLink = {
  props: ['to'],
  template: '<a :data-to="JSON.stringify(to)"><slot /></a>',
};
export const destino = elemento => JSON.parse(elemento.attributes('data-to'));

export const INSTAGRAM = {
  id: 61,
  name: 'lojaexemplo',
  channel_type: 'Channel::Instagram',
  provider_name: 'lojaexemplo',
};
export const PAGINA = {
  id: 71,
  name: 'Loja Exemplo',
  channel_type: 'Channel::FacebookPage',
  page_id: '900',
};
export const EU = { id: 1, name: 'Ana Souza', role: 'administrator' };

// `estado` é lido a cada consulta: o teste muda a conta, as flags e os canais sem montar outra loja.
export const criarLoja = (estado, acoes = {}) =>
  createStore({
    getters: {
      'accounts/isFeatureEnabledonAccount': () => (conta, nome) =>
        conta === 7 && (estado.flags || []).includes(nome),
      'accounts/getAccount': () => id =>
        id === 7 && estado.contaCarregada !== false
          ? { id: 7, name: 'Loja', features: estado.funcoes || {} }
          : {},
      'inboxes/getInboxes': () => estado.caixas || [],
      'inboxes/getInbox': () => id =>
        (estado.caixas || []).find(caixa => caixa.id === Number(id)) || {},
      'globalConfig/get': () => ({ whatsappConnectionHelpEmail: '' }),
      getCurrentUser: () => EU,
      getCurrentRole: () => estado.papel || 'administrator',
    },
    mutations: {
      'inboxes/SET_INBOXES_UI_FLAG': (_, marca) => {
        estado.marcaDosCanais = marca;
      },
    },
    actions: {
      'inboxes/get': () => true,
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
    Avatar: true,
    PedirAjudaAEquipe: {
      props: ['motivo', 'prefixo', 'linhas'],
      template:
        '<button data-pedir-ajuda :data-motivo="motivo" :data-prefixo="prefixo" />',
    },
    ...stubs,
  },
});
