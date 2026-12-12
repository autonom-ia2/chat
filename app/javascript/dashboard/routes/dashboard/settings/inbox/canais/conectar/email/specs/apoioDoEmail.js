// #3793 PR 5 — o que os testes da jornada do e-mail têm em comum: os textos de verdade (pt_BR), a loja e os componentes
// trocados por versões simples (o campo, a escolha, a moldura).
import { createStore } from 'vuex';
import canais from 'dashboard/i18n/locale/pt_BR/canaisDeAtendimento.json';
import email from 'dashboard/i18n/locale/pt_BR/conectarEmail.json';
import inboxMgmt from 'dashboard/i18n/locale/pt_BR/inboxMgmt.json';

const CATALOGO = { ...canais, ...email, ...inboxMgmt };

export const traduzir = (chave, valores = {}) => {
  const achado = chave.split('.').reduce((no, parte) => no?.[parte], CATALOGO);
  if (typeof achado !== 'string') return chave;
  return Object.entries(valores).reduce(
    (resultado, [nome, valor]) => resultado.split(`{${nome}}`).join(valor),
    achado.split("{'@'}").join('@')
  );
};

export const EU = {
  id: 1,
  name: 'Ana Souza',
  email: 'ana@loja.com.br',
  role: 'administrator',
};

export const criarLoja = (estado, mutacoes = {}) =>
  createStore({
    getters: {
      'accounts/isFeatureEnabledonAccount': () => (conta, nome) =>
        conta === 7 && nome === 'conectar_email_novo' && !!estado.flag,
      'accounts/getAccount': () => id =>
        id === 7 ? { id: 7, name: 'Loja', features: {} } : {},
      'inboxes/getInboxes': () => estado.caixas || [],
      'inboxes/getInbox': () => id =>
        (estado.caixas || []).find(caixa => caixa.id === Number(id)) || {},
      'agents/getAgents': () => estado.equipe || [EU],
      'globalConfig/get': () => ({
        installationName: estado.marca || 'Autonom.ia',
        whatsappConnectionHelpEmail: estado.endereco || '',
      }),
      getCurrentUser: () => EU,
    },
    mutations: { 'inboxes/ADD_INBOXES': () => {}, ...mutacoes },
    actions: { 'agents/get': () => true, 'accounts/get': () => {} },
  });

const Input = {
  props: ['modelValue', 'label', 'message', 'type', 'messageType'],
  emits: ['update:modelValue'],
  template: `<label>{{ label }}<input :type="type" :value="modelValue"
    @input="$emit('update:modelValue', $event.target.value)" />
    <span data-mensagem :data-tipo="messageType">{{ message }}</span></label>`,
};
const Moldura = {
  props: ['titulo', 'passo'],
  template:
    '<div data-moldura><h1>{{ titulo }}</h1><slot name="apoio" /><slot /></div>',
};
export const RouterLink = {
  props: ['to'],
  template: '<a :data-to="JSON.stringify(to)"><slot /></a>',
};

export const global = (loja, rota) => ({
  plugins: [loja],
  mocks: { $t: traduzir, $route: rota },
  stubs: {
    RouterLink,
    Input,
    MolduraDaJornada: Moldura,
    ChoiceSelect: {
      props: ['modelValue', 'options'],
      template: '<span data-prazo>{{ modelValue }}</span>',
    },
  },
});
