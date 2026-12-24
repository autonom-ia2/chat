import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import { ref } from 'vue';
import AdicionarCanalPage from '../adicionar/AdicionarCanalPage.vue';
import { catalogoDeCanais } from '../adicionar/catalogoDeCanais';
import ptBR from 'dashboard/i18n/locale/pt_BR/canaisDeAtendimento.json';
import { guardarVolta } from 'dashboard/routes/dashboard/autonomia/agentes/utils/voltaAoAgente';

// #3649 — Adicionar canal: o topo sugere o canal que falta, o WhatsApp vem em dois cartões que dizem a diferença, cada
// cartão leva ao formulário de sempre, e o canal não liberado traz o pedido à equipe.

const traduzir = (chave, valores = {}) => {
  const achado = chave.split('.').reduce((no, parte) => no?.[parte], ptBR);
  if (typeof achado !== 'string') return chave;
  return Object.entries(valores).reduce(
    (resultado, [nome, valor]) => resultado.split(`{${nome}}`).join(valor),
    achado
  );
};

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }),
}));

const push = vi.fn();
const replace = vi.fn();
const rota = { name: 'settings_inbox_new', query: {}, params: {} };
vi.mock('vue-router', () => ({
  useRouter: () => ({ push, replace }),
  useRoute: () => rota,
}));

const abrirEmail = vi.fn();
vi.mock('../adicionar/abrirEmail', () => ({
  abrirEmail: endereco => abrirEmail(endereco),
}));

const meta = { bloqueada: false };
const TODAS = {
  channel_website: true,
  channel_email: true,
  channel_facebook: true,
  channel_instagram: true,
  channel_voice: false,
};
const conta = { funcoes: { ...TODAS } };
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(7),
    currentAccount: ref({ id: 7, name: 'Loja', features: conta.funcoes }),
    isOnChatwootCloud: ref(false),
    isCloudFeatureEnabled: () => false,
    isMetaInboxCreationDisabled: ref(meta.bloqueada),
  }),
}));

const CELULAR = {
  id: 1,
  channel_type: 'Channel::Api',
  waha_provider: true,
};
const INSTAGRAM = { id: 2, channel_type: 'Channel::Instagram' };
const SITE = { id: 3, channel_type: 'Channel::WebWidget' };

const estado = { caixas: [], endereco: '', agentes: [] };
const pedirAgentes = vi.fn();

const montar = async () => {
  const store = createStore({
    getters: {
      'inboxes/getInboxes': () => estado.caixas,
      'globalConfig/get': () => ({
        whatsappConnectionHelpEmail: estado.endereco,
      }),
      getCurrentUser: () => ({ name: 'Ana' }),
      'agents/getAgents': () => estado.agentes,
    },
    actions: { 'agents/get': pedirAgentes },
  });
  const wrapper = mount(AdicionarCanalPage, {
    global: {
      plugins: [store],
      mocks: { $t: traduzir },
      stubs: {
        RouterLink: {
          props: ['to'],
          template: '<a :data-to="JSON.stringify(to)"><slot /></a>',
        },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const destino = elemento => JSON.parse(elemento.attributes('data-to'));

describe('AdicionarCanalPage', () => {
  beforeEach(() => {
    estado.caixas = [];
    estado.endereco = '';
    estado.agentes = [];
    pedirAgentes.mockClear();
    conta.funcoes = { ...TODAS };
    rota.query = {};
    window.chatwootConfig = {
      fbAppId: '1',
      instagramAppId: '2',
      whatsappAppId: '3',
    };
    push.mockClear();
    replace.mockClear();
    abrirEmail.mockClear();
    meta.bloqueada = false;
  });

  // #4147
  it('quem veio do agente volta a ele pelo topo e vê a sugestão do WhatsApp do celular; pelo menu, nada muda', async () => {
    guardarVolta({ conta: 7, passo: 'conectar', id: 5, nome: 'Clara' });
    rota.params = { accountId: '7' };
    estado.caixas = [CELULAR];
    let wrapper = await montar();
    expect(destino(wrapper.find('[data-voltar]')).name).toBe(
      'settings_inbox_list'
    );
    expect(
      wrapper.find('[data-comece-por-aqui]').attributes('data-sugestao')
    ).toBe('instagram');

    rota.query = { de: 'agente' };
    wrapper = await montar();
    expect(destino(wrapper.find('[data-voltar]'))).toEqual({
      name: 'autonomia_agent_panel',
      params: { accountId: '7', agentId: 5 },
      query: { opcao: 'seguro' },
    });
    const comece = wrapper.find('[data-comece-por-aqui]');
    expect(comece.attributes('data-sugestao')).toBe('whatsapp_api');
    expect(comece.text()).toContain(
      'Leia um QR Code com o celular da empresa e pronto.'
    );
    expect(comece.text()).not.toContain('ainda não tem WhatsApp');
    window.sessionStorage.clear();
    rota.params = {};
  });

  it('pergunta por onde os clientes vão falar e sugere o WhatsApp do celular a quem ainda não tem WhatsApp', async () => {
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe(
      'Por onde seus clientes vão falar com você?'
    );
    const comece = wrapper.find('[data-comece-por-aqui]');
    expect(comece.attributes('data-sugestao')).toBe('whatsapp_api');
    expect(comece.text()).toContain('WhatsApp do celular');
    const ligar = comece.find('[data-comece-ligar]');
    // O mesmo texto do cartão do WhatsApp do celular: um destino, um nome.
    expect(ligar.text()).toBe('Conectar com QR Code');
    expect(destino(ligar)).toEqual({
      name: 'settings_inboxes_page_channel',
      params: { accountId: 7, sub_page: 'whatsapp_api' },
    });
  });

  it('com o WhatsApp ligado, sugere o Instagram; com os três, não sugere nada', async () => {
    estado.caixas = [CELULAR];
    let wrapper = await montar();
    expect(
      wrapper.find('[data-comece-por-aqui]').attributes('data-sugestao')
    ).toBe('instagram');

    estado.caixas = [CELULAR, INSTAGRAM, SITE];
    wrapper = await montar();
    expect(wrapper.find('[data-comece-por-aqui]').exists()).toBe(false);
  });

  it('o WhatsApp vem em dois cartões que dizem a diferença; o oficial vai direto à Meta', async () => {
    const wrapper = await montar();
    const cartoes = wrapper.findAll(
      '[data-grupo="whatsapp"] [data-canal-novo]'
    );
    expect(cartoes.map(c => c.attributes('data-canal-novo'))).toEqual([
      'whatsapp_api',
      'whatsapp',
    ]);
    expect(cartoes[0].text()).toContain('A Meta não cobra nada');
    expect(cartoes[1].text()).toContain('A Meta cobra algumas mensagens');
    expect(cartoes[1].text()).toContain('Entrar com o Facebook');
    expect(destino(cartoes[1].find('[data-escolher]'))).toEqual({
      name: 'settings_inboxes_page_channel',
      params: { accountId: 7, sub_page: 'whatsapp' },
      query: { provider: 'whatsapp' },
    });
  });

  it('sem o aplicativo do WhatsApp na instalação, o oficial não promete entrar pelo Facebook', async () => {
    window.chatwootConfig = { fbAppId: '1', instagramAppId: '2' };
    const wrapper = await montar();
    expect(wrapper.find('[data-canal-novo="whatsapp"]').text()).toContain(
      'Conectar o WhatsApp oficial'
    );
  });

  it('o WhatsApp oficial abre as outras formas de conectar, cada uma direto no formulário certo', async () => {
    const wrapper = await montar();
    const oficial = wrapper.find('[data-canal-novo="whatsapp"]');
    const abrir = oficial.find('[data-outro-jeito]');
    expect(abrir.attributes('aria-expanded')).toBe('false');
    await abrir.trigger('click');
    expect(abrir.attributes('aria-expanded')).toBe('true');
    const formas = oficial.findAll('[data-outra-forma]');
    expect(formas.map(f => f.text())).toEqual([
      'Tenho o token da Cloud API',
      'Meu número está na Twilio',
    ]);
    expect(formas.map(f => destino(f))).toEqual([
      {
        name: 'settings_inboxes_page_channel',
        params: { accountId: 7, sub_page: 'whatsapp' },
        query: { provider: 'whatsapp_manual' },
      },
      {
        name: 'settings_inboxes_page_channel',
        params: { accountId: 7, sub_page: 'whatsapp' },
        query: { provider: 'twilio' },
      },
    ]);
    // O do celular não tem outras formas.
    expect(
      wrapper
        .find('[data-canal-novo="whatsapp_api"] [data-outro-jeito]')
        .exists()
    ).toBe(false);
  });

  it('com a criação pela Meta bloqueada, o oficial vai ao cadastro manual, sem prometer o Facebook', async () => {
    meta.bloqueada = true;
    const wrapper = await montar();
    const oficial = wrapper.find('[data-canal-novo="whatsapp"]');
    expect(oficial.text()).toContain('Conectar o WhatsApp oficial');
    expect(destino(oficial.find('[data-escolher]')).query).toEqual({
      provider: 'whatsapp_manual',
    });
    // O botão principal já é o cadastro à mão: embaixo, só a Twilio.
    expect(
      oficial
        .findAll('[data-outra-forma]')
        .map(f => f.attributes('data-outra-forma'))
    ).toEqual(['twilio']);
  });

  it('os quatro de todo dia ficam à vista; os outros, recolhidos até a pessoa abrir', async () => {
    const wrapper = await montar();
    expect(
      wrapper
        .findAll('[data-grupo="principais"] [data-canal-novo]')
        .map(c => c.attributes('data-canal-novo'))
    ).toEqual(['instagram', 'facebook', 'email', 'website']);
    const botao = wrapper.find('[data-outros-canais]');
    expect(botao.attributes('aria-expanded')).toBe('false');
    // v-show: a lista existe, escondida.
    expect(wrapper.find('#novo-canal-outros').attributes('style')).toContain(
      'display: none'
    );
    await botao.trigger('click');
    expect(botao.attributes('aria-expanded')).toBe('true');
    expect(
      wrapper.find('#novo-canal-outros').attributes('style') || ''
    ).not.toContain('display: none');
    expect(
      wrapper
        .findAll('#novo-canal-outros [data-canal-novo]')
        .map(c => c.attributes('data-canal-novo'))
    ).toEqual(['telegram', 'line', 'sms', 'voice', 'whatsapp_call', 'api']);
  });

  it('canal não liberado não leva a lugar nenhum: pede à equipe por e-mail e mostra o endereço', async () => {
    conta.funcoes = { ...TODAS, channel_instagram: false };
    estado.caixas = [CELULAR];
    estado.endereco = 'ajuda@exemplo.com';
    const wrapper = await montar();

    // A sugestão pula o canal que a conta não pode ligar.
    expect(
      wrapper.find('[data-comece-por-aqui]').attributes('data-sugestao')
    ).toBe('website');

    const cartao = wrapper.find('[data-canal-novo="instagram"]');
    expect(cartao.find('[data-escolher]').exists()).toBe(false);
    expect(cartao.text()).toContain(
      'Ainda não está na sua conta. A nossa equipe libera.'
    );
    await cartao.find('[data-pedir-para-liberar]').trigger('click');
    const [endereco] = abrirEmail.mock.calls[0];
    expect(endereco.startsWith('mailto:ajuda@exemplo.com?subject=')).toBe(true);
    expect(decodeURIComponent(endereco)).toContain(
      'Ajuda para conectar o canal Instagram na conta 7'
    );
    expect(decodeURIComponent(endereco)).toContain('ainda não está liberado');
    const aviso = cartao.find('[data-endereco-da-ajuda]');
    expect(aviso.text()).toContain('Se ele abriu, toque em Enviar.');
    expect(aviso.text()).toContain('ajuda@exemplo.com');
    expect(aviso.find('[data-copiar-endereco]').text()).toBe(
      'Copiar o endereço'
    );
  });

  it('sem o endereço da equipe, o pedido leva à Central de Ajuda', async () => {
    conta.funcoes = { ...TODAS, channel_website: false };
    const wrapper = await montar();
    await wrapper
      .find('[data-canal-novo="website"] [data-pedir-para-liberar]')
      .trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'central_de_ajuda',
      params: { accountId: 7 },
    });
  });

  it('quem saiu no meio do login do e-mail vê o aviso no lugar da sugestão e entra de novo', async () => {
    rota.query = { oauth_error: 'access_denied' };
    const wrapper = await montar();
    expect(wrapper.find('[data-comece-por-aqui]').exists()).toBe(false);
    const aviso = wrapper.find('[data-erro-de-login]');
    expect(aviso.attributes('data-erro')).toBe('CANCELADO');
    expect(aviso.text()).toContain('Nada foi conectado.');
    expect(destino(aviso.find('[data-entrar-de-novo]'))).toEqual({
      name: 'settings_inboxes_page_channel',
      params: { accountId: 7, sub_page: 'email' },
    });
    // O parâmetro fica: a página de fora troca o componente quando o endereço muda, e o aviso sumiria.
    expect(replace).not.toHaveBeenCalled();
  });

  it('falha de passagem na volta do login (troca do token) deixa entrar de novo, sem culpar a Microsoft', async () => {
    rota.query = { oauth_error: 'token_exchange_failed' };
    const wrapper = await montar();
    const aviso = wrapper.find('[data-erro-de-login]');
    expect(aviso.attributes('data-erro')).toBe('FALHOU');
    expect(aviso.text()).not.toContain('Microsoft');
    expect(aviso.find('[data-entrar-de-novo]').exists()).toBe(true);
  });

  it('quem recusou a permissão na Microsoft (AADSTS65004) entra de novo', async () => {
    rota.query = { oauth_error: 'AADSTS65004' };
    const wrapper = await montar();
    const aviso = wrapper.find('[data-erro-de-login]');
    expect(aviso.attributes('data-erro')).toBe('CANCELADO');
    expect(aviso.find('[data-entrar-de-novo]').exists()).toBe(true);
  });

  it('quem não pode trocar a entrada de uma caixa vê a quem pedir, sem entrar de novo nem pedir à equipe', async () => {
    rota.query = { oauth_error: 'sem_permissao_para_trocar' };
    estado.agentes = [
      { id: 1, role: 'administrator', available_name: 'Bruna' },
      { id: 2, role: 'agent', available_name: 'Caio' },
    ];
    const wrapper = await montar();
    const aviso = wrapper.find('[data-erro-de-login]');
    expect(aviso.attributes('data-erro')).toBe('SO_O_ADMINISTRADOR');
    expect(aviso.text()).toContain('peça a Bruna');
    expect(destino(aviso.find('[data-ver-caixa]'))).toEqual({
      name: 'settings_inbox_list',
      params: { accountId: 7 },
    });
    expect(aviso.find('[data-entrar-de-novo]').exists()).toBe(false);
    expect(aviso.find('[data-pedir-ajuda]').exists()).toBe(false);
    expect(pedirAgentes).not.toHaveBeenCalled();
  });

  it('sem a lista de pessoas, pede a lista e fala de quem administra a conta', async () => {
    rota.query = { oauth_error: 'sem_permissao_para_trocar', caixa: '12' };
    const wrapper = await montar();
    expect(pedirAgentes).toHaveBeenCalledTimes(1);
    expect(wrapper.find('[data-comece-por-aqui]').exists()).toBe(false);
    expect(
      destino(wrapper.find('[data-erro-de-login] [data-ver-caixa]'))
    ).toEqual({
      name: 'settings_inbox_show',
      params: { accountId: 7, inboxId: 12 },
    });
    expect(wrapper.find('[data-erro-de-login]').text()).toContain(
      'peça a quem administra a conta'
    );
  });

  it('login recusado pela Microsoft não manda tentar de novo: pede ajuda à equipe com o código', async () => {
    rota.query = { oauth_error: 'AADSTS50194' };
    estado.endereco = 'ajuda@exemplo.com';
    const wrapper = await montar();
    const aviso = wrapper.find('[data-erro-de-login]');
    expect(aviso.attributes('data-erro')).toBe('RECUSADO');
    expect(aviso.find('[data-entrar-de-novo]').exists()).toBe(false);
    await aviso.find('[data-pedir-ajuda]').trigger('click');
    expect(decodeURIComponent(abrirEmail.mock.calls[0][0])).toContain(
      'AADSTS50194'
    );
    expect(aviso.find('[data-endereco-da-ajuda]').exists()).toBe(true);
  });
});

describe('catalogoDeCanais', () => {
  it('o canal API leva o nome que a instalação dá a ele', () => {
    const api = catalogoDeCanais({ nomeDaApi: 'Integração X' }).find(
      canal => canal.id === 'api'
    );
    expect(api.titulo).toBe('Integração X');
    expect(catalogoDeCanais().find(canal => canal.id === 'api').titulo).toBe(
      ''
    );
  });

  it('o TikTok só aparece na instalação que tem o aplicativo dele', () => {
    const ids = config =>
      catalogoDeCanais({ funcoes: TODAS, config }).map(c => c.id);
    expect(ids({})).not.toContain('tiktok');
    expect(ids({ tiktokAppId: '9' })).toContain('tiktok');
  });

  it('as ligações dependem da função de voz da conta', () => {
    const voz = funcoes =>
      catalogoDeCanais({ funcoes, config: {} }).find(c => c.id === 'voice')
        .liberado;
    expect(voz(TODAS)).toBe(false);
    expect(voz({ ...TODAS, channel_voice: true })).toBe(true);
  });
});
