import { reactive } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import RenovarAChave from '../RenovarAChave.vue';
import EmailOauthAppAPI from 'dashboard/api/channel/emailOauthApp';
import { criarLoja, global, traduzir } from './apoioDoEmail';

// #3793 PR 7 (r1) — renovar a chave sem entrar de novo: o passo do segredo, o pronto que diz que os e-mails voltam, e
// as saídas quando a chave não abre ou o app sumiu.

vi.mock('vue-i18n', async () => {
  const { h } = await import('vue');
  const { traduzir: t } = await import('./apoioDoEmail');
  // O texto com o valor num slot: a frase vem antes do marcador, o slot no lugar dele.
  const I18nT = {
    props: ['keypath', 'tag'],
    setup:
      (props, { slots }) =>
      () =>
        h(props.tag || 'span', [
          t(props.keypath).split('{')[0],
          ...Object.values(slots).map(slot => slot()),
        ]),
  };
  return { I18nT, useI18n: () => ({ t, locale: { value: 'pt_BR' } }) };
});
const { push, replace } = vi.hoisted(() => ({
  push: vi.fn(),
  replace: vi.fn(),
}));
const rota = reactive({
  name: 'settings_inbox_renovar_chave',
  params: { accountId: '7', inboxId: '60' },
  query: {},
});
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push, replace, resolve: () => ({ href: '/app/x' }) }),
}));
vi.mock('dashboard/api/channel/emailOauthApp', () => ({
  default: { get: vi.fn(), update: vi.fn() },
}));
vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: vi.fn(() => Promise.resolve()),
}));

const caixa = extra => ({
  id: 60,
  name: 'Contato',
  channel_type: 'Channel::Email',
  email: 'contato@loja.com.br',
  provider: 'microsoft',
  email_motivo_da_queda: 'chave_recusada',
  ...extra,
});
const CLIENT_ID = '11111111-2222-3333-4444-555555555555';

const montar = async caixaDaTela => {
  const wrapper = mount(RenovarAChave, {
    global: global(criarLoja({ caixas: [caixaDaTela] }), rota),
  });
  await flushPromises();
  return wrapper;
};

// A lista de caixas vazia: a busca acha (true) ou falha (false).
const semCaixas = buscou => {
  const loja = criarLoja({ caixas: [] });
  loja.hotUpdate({ actions: { 'inboxes/get': () => buscou } });
  return mount(RenovarAChave, { global: global(loja, rota) });
};

beforeEach(() => {
  push.mockReset();
  replace.mockReset();
  sessionStorage.clear();
  EmailOauthAppAPI.get.mockReset().mockResolvedValue({
    data: { configured: true, source: 'account', client_id: CLIENT_ID },
  });
  EmailOauthAppAPI.update.mockReset().mockResolvedValue({ data: {} });
});

it('Microsoft: o passo leva direto aos segredos do app, e salvar grava a chave com o prazo', async () => {
  const wrapper = await montar(caixa());
  expect(EmailOauthAppAPI.get).toHaveBeenCalledWith('microsoft');
  expect(wrapper.find('h1').text()).toBe(
    traduzir('CONECTAR_EMAIL.RENOVAR.TITULO_MICROSOFT')
  );
  expect(wrapper.html()).toContain(CLIENT_ID);
  expect(wrapper.find('[data-prazo-escolhido] .whitespace-nowrap').text()).toBe(
    traduzir('INBOX_MGMT.OAUTH_CREDENTIALS.SECRET_EXPIRY_MONTHS', {
      meses: 24,
    })
  );

  await wrapper.find('[data-campo="segredo"] input').setValue('  novo  ');
  await wrapper.find('[data-colar-segredo]').trigger('submit');
  await flushPromises();

  expect(EmailOauthAppAPI.update).toHaveBeenCalledWith('microsoft', {
    clientSecret: 'novo',
    segredoVenceEm: expect.any(String),
    segredoVenceEstimado: false,
  });
  expect(wrapper.find('[data-chave-salva]').text()).toContain(
    traduzir('CONECTAR_EMAIL.RENOVAR.PRONTO.VOLTAM', {
      email: 'contato@loja.com.br',
      oProvedor: 'a Microsoft',
    })
  );
});

it('Google: salva só o segredo, e a caixa que não estava parada continua recebendo', async () => {
  const wrapper = await montar(
    caixa({ provider: 'google', email_motivo_da_queda: null })
  );
  expect(EmailOauthAppAPI.get).toHaveBeenCalledWith('google');
  expect(wrapper.find('[data-prazo-escolhido]').exists()).toBe(false);

  await wrapper.find('[data-campo="segredo"] input').setValue(' GOCSPX-novo ');
  await wrapper.find('[data-colar-segredo]').trigger('submit');
  await flushPromises();

  expect(EmailOauthAppAPI.update).toHaveBeenCalledWith('google', {
    clientSecret: 'GOCSPX-novo',
  });
  expect(wrapper.find('[data-chave-salva]').text()).toContain(
    traduzir('CONECTAR_EMAIL.RENOVAR.PRONTO.CONTINUA', {
      email: 'contato@loja.com.br',
      oProvedor: 'o Google',
    })
  );
});

it('o campo vazio e a ID do segredo no lugar do valor não salvam', async () => {
  const wrapper = await montar(caixa());
  await wrapper.find('[data-colar-segredo]').trigger('submit');
  await flushPromises();
  expect(wrapper.find('[data-mensagem]').text()).toBe(
    traduzir('CONECTAR_EMAIL.RENOVAR.FALTA')
  );

  await wrapper.find('[data-campo="segredo"] input').setValue(CLIENT_ID);
  await wrapper.find('[data-colar-segredo]').trigger('submit');
  await flushPromises();
  expect(wrapper.find('[data-mensagem]').text()).toBe(
    traduzir('CONECTAR_EMAIL.M3.PARECE_ID')
  );
  expect(EmailOauthAppAPI.update).not.toHaveBeenCalled();
});

it('não salvou: avisa ali mesmo e deixa tentar de novo', async () => {
  EmailOauthAppAPI.update.mockRejectedValue(new Error('500'));
  const wrapper = await montar(caixa());
  await wrapper.find('[data-campo="segredo"] input').setValue('novo');
  await wrapper.find('[data-colar-segredo]').trigger('submit');
  await flushPromises();
  expect(wrapper.text()).toContain(
    traduzir('CONECTAR_EMAIL.GUIA.SALVAR_ERRO.TITULO')
  );
  expect(wrapper.find('[data-chave-salva]').exists()).toBe(false);
});

it('a chave não abriu duas vezes: traz o pedido de ajuda', async () => {
  EmailOauthAppAPI.get.mockRejectedValue(new Error('500'));
  const wrapper = await montar(caixa());
  expect(wrapper.find('[data-chave-nao-abriu]').text()).not.toContain(
    traduzir('CONECTAR_EMAIL.RENOVAR.NAO_ABRIU.AJUDA')
  );
  await wrapper.find('[data-tentar-de-novo]').trigger('click');
  await flushPromises();
  expect(wrapper.find('[data-chave-nao-abriu]').text()).toContain(
    traduzir('CONECTAR_EMAIL.RENOVAR.NAO_ABRIU.AJUDA')
  );
});

it('a chave não abriu: um toque tenta de novo', async () => {
  EmailOauthAppAPI.get.mockRejectedValueOnce(new Error('500'));
  const wrapper = await montar(caixa());
  expect(wrapper.find('[data-chave-nao-abriu]').exists()).toBe(true);
  await wrapper.find('[data-tentar-de-novo]').trigger('click');
  await flushPromises();
  expect(wrapper.find('[data-chave-nao-abriu]').exists()).toBe(false);
  expect(wrapper.find('[data-colar-segredo]').exists()).toBe(true);
});

it('sem chave na conta: leva a criar do zero, já com o e-mail da caixa', async () => {
  EmailOauthAppAPI.get.mockResolvedValue({ data: { configured: false } });
  const wrapper = await montar(caixa());
  await wrapper.find('[data-sem-chave] [data-do-zero]').trigger('click');
  expect(push).toHaveBeenCalledWith({
    name: 'settings_inboxes_page_channel',
    params: { accountId: '7', sub_page: 'email' },
    query: { passo: 'm0' },
  });
});

it('a lista que não carregou não chuta o provedor no título', async () => {
  const wrapper = semCaixas(false);
  await flushPromises();
  expect(wrapper.find('h1').text()).toBe(
    traduzir('CONECTAR_EMAIL.RENOVAR.TITULO_NEUTRO')
  );
});

it('caixa de senha: não há chave a renovar, e a página volta ao canal', async () => {
  const wrapper = await montar(
    caixa({ provider: null, imap_address: 'imap.loja.com.br' })
  );
  expect(EmailOauthAppAPI.get).not.toHaveBeenCalled();
  expect(replace).toHaveBeenCalledWith({
    name: 'settings_inbox_show',
    params: { accountId: '7', inboxId: 60 },
  });
  expect(wrapper.find('[data-colar-segredo]').exists()).toBe(false);
});

it('Google: o ID do app colado no lugar da chave avisa e não salva', async () => {
  const wrapper = await montar(caixa({ provider: 'google' }));
  await wrapper
    .find('[data-campo="segredo"] input')
    .setValue('123-abc.apps.googleusercontent.com');
  await wrapper.find('[data-colar-segredo]').trigger('submit');
  await flushPromises();
  expect(wrapper.find('[data-mensagem]').text()).toBe(
    traduzir('CONECTAR_EMAIL.RENOVAR.GOOGLE.PARECE_ID')
  );
  expect(EmailOauthAppAPI.update).not.toHaveBeenCalled();
});

it('Google: a chave que não começa com GOCSPX- avisa e não salva', async () => {
  const wrapper = await montar(caixa({ provider: 'google' }));
  await wrapper.find('[data-campo="segredo"] input').setValue('abc123');
  expect(wrapper.find('[data-mensagem]').text()).toBe('');
  await wrapper.find('[data-colar-segredo]').trigger('submit');
  await flushPromises();
  expect(wrapper.find('[data-mensagem]').text()).toBe(
    traduzir('CONECTAR_EMAIL.RENOVAR.GOOGLE.FORMATO')
  );
  expect(EmailOauthAppAPI.update).not.toHaveBeenCalled();
});

it('chave da plataforma: não abre o formulário, pede a renovação à equipe', async () => {
  EmailOauthAppAPI.get.mockResolvedValue({
    data: { configured: true, source: 'global', client_id: null },
  });
  const wrapper = await montar(caixa());
  expect(wrapper.find('[data-chave-da-plataforma]').exists()).toBe(true);
  expect(wrapper.find('[data-colar-segredo]').exists()).toBe(false);
});

it('caixa que não existe mais: leva à lista de canais', async () => {
  const wrapper = semCaixas(true);
  await flushPromises();
  expect(replace).toHaveBeenCalledWith({
    name: 'settings_inbox_list',
    params: { accountId: '7' },
    query: { aviso: 'canal-sumiu' },
  });
  expect(EmailOauthAppAPI.get).not.toHaveBeenCalled();
  expect(wrapper.find('[data-colar-segredo]').exists()).toBe(false);
});

it('a lista de caixas não carregou: avisa que não abriu, sem mandar à lista', async () => {
  const wrapper = semCaixas(false);
  await flushPromises();
  expect(replace).not.toHaveBeenCalled();
  expect(wrapper.find('[data-chave-nao-abriu]').exists()).toBe(true);
  await wrapper.find('[data-tentar-de-novo]').trigger('click');
  await flushPromises();
  expect(replace).not.toHaveBeenCalled();
  expect(wrapper.find('[data-chave-nao-abriu]').text()).toContain(
    traduzir('CONECTAR_EMAIL.RENOVAR.NAO_ABRIU.AJUDA')
  );
});
