import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import CanaisDeAtendimentoPage from '../CanaisDeAtendimentoPage.vue';
import ptBR from 'dashboard/i18n/locale/pt_BR/canaisDeAtendimento.json';

// #3614 — a lista nova de Canais de atendimento: o que precisa da pessoa primeiro, o conserto leva ao lugar certo, quem não
// pode mexer vê a quem pedir, e apagar diz o que se perde.

// Os textos de verdade do catálogo pt_BR.
const traduzir = (chave, valores = {}) => {
  const texto = chave.split('.').reduce((no, parte) => no?.[parte], ptBR);
  if (typeof texto !== 'string') return chave;
  return Object.entries(valores).reduce(
    (resultado, [nome, valor]) => resultado.split(`{${nome}}`).join(valor),
    texto
  );
};

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }),
}));

const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));

const alerta = vi.fn();
vi.mock('dashboard/composables', () => ({ useAlert: m => alerta(m) }));

const AGORA = 2_000_000;
vi.mock('dashboard/components-next/conversa-canal/useAgora', async () => {
  const { ref } = await vi.importActual('vue');
  return { useAgora: () => ref(2_000_000) };
});

const CAIU = {
  id: 2,
  name: 'Loja Centro',
  channel_type: 'Channel::Api',
  waha_provider: true,
  waha_phone_number: '+5511987654321',
  waha_desconectada: true,
  waha_desconectada_desde: AGORA - 2 * 3600,
};
const CONSERTO = {
  id: 3,
  name: 'Suporte',
  channel_type: 'Channel::Api',
  waha_provider: true,
  waha_phone_number: '+5511911112222',
  waha_desconectada: true,
  waha_motivo: 'engine_issue',
};
const INSTAGRAM = {
  id: 4,
  name: 'loja.oficial',
  channel_type: 'Channel::Instagram',
  reauthorization_required: true,
};
const OK = {
  id: 1,
  name: 'Atendimento',
  channel_type: 'Channel::Api',
  waha_provider: true,
  waha_phone_number: '+5511900001111',
};
const EMAIL = {
  id: 5,
  name: 'Contato',
  channel_type: 'Channel::Email',
  email: 'contato@loja.com',
};

const estado = {
  caixas: [],
  carrega: true,
  apaga: true,
  permissoes: ['administrator'],
  funcao: null,
};

const DialogFalso = {
  props: ['title'],
  emits: ['confirm'],
  data: () => ({ aberto: false }),
  methods: {
    open() {
      this.aberto = true;
    },
    close() {
      this.aberto = false;
    },
  },
  template: `<div v-if="aberto" data-dialog><h3>{{ title }}</h3><slot /><form @submit.prevent="$emit('confirm')"><slot name="footer" /></form></div>`,
};

const montar = async () => {
  const store = createStore({
    state: () => ({ caixas: estado.caixas }),
    getters: {
      'inboxes/getInboxes': s => s.caixas,
      'inboxes/getUIFlags': () => ({ isFetching: false }),
      getCurrentAccountId: () => 1,
      getCurrentCustomRoleId: () => estado.funcao,
      getCurrentUser: () => ({
        accounts: [{ id: 1, permissions: estado.permissoes }],
      }),
    },
    mutations: {
      tirar: (s, id) => {
        s.caixas = s.caixas.filter(caixa => caixa.id !== id);
      },
    },
    actions: {
      'inboxes/get': () => estado.carrega,
      'inboxes/delete': ({ commit }, id) => {
        if (!estado.apaga) throw new Error('falhou');
        commit('tirar', id);
      },
    },
  });
  const wrapper = mount(CanaisDeAtendimentoPage, {
    global: {
      plugins: [store],
      mocks: { $t: traduzir },
      stubs: {
        RouterLink: {
          props: ['to'],
          template: '<a :data-to="JSON.stringify(to)"><slot /></a>',
        },
        Dialog: DialogFalso,
      },
    },
  });
  await flushPromises();
  return wrapper;
};

describe('CanaisDeAtendimentoPage', () => {
  beforeEach(() => {
    estado.caixas = [OK, CAIU, CONSERTO, INSTAGRAM, EMAIL];
    estado.carrega = true;
    estado.apaga = true;
    estado.permissoes = ['administrator'];
    estado.funcao = null;
    push.mockClear();
    alerta.mockClear();
  });

  it('mostra primeiro o que precisa da pessoa; o em conserto fica em Estamos cuidando', async () => {
    const wrapper = await montar();
    const secoes = wrapper.findAll('section');
    expect(secoes[0].attributes()).toHaveProperty('data-precisa-atencao');
    expect(secoes[1].attributes()).toHaveProperty('data-cuidando');
    const atencao = wrapper.findAll('[data-precisa-atencao] [data-atencao]');
    expect(atencao.map(c => c.attributes('data-atencao'))).toEqual([
      'caiu',
      'pede_login',
    ]);
    expect(atencao[0].text()).toContain(
      'O WhatsApp Loja Centro se desconectou há 2 horas.'
    );
    expect(atencao[1].text()).toContain(
      'O Instagram pediu para entrar de novo na conta loja.oficial.'
    );
    const cuidando = wrapper.find('[data-cuidando]');
    expect(cuidando.text()).toContain('Estamos cuidando');
    expect(cuidando.text()).toContain(
      'Estamos consertando a conexão do WhatsApp Suporte. Você não precisa fazer nada.'
    );
    expect(cuidando.find('[data-resolver]').exists()).toBe(false);
  });

  it('canal que já se chama WhatsApp não repete a palavra', async () => {
    estado.caixas = [{ ...CAIU, name: 'WhatsApp Vendas' }];
    const wrapper = await montar();
    expect(wrapper.find('[data-atencao]').text()).toContain(
      'O WhatsApp Vendas se desconectou'
    );
  });

  it('cada linha tem um selo com texto do estado', async () => {
    const wrapper = await montar();
    const selo = id =>
      wrapper.find(`[data-canal="${id}"] [data-selo]`).text().trim();
    expect(selo(OK.id)).toBe('Funcionando');
    expect(selo(CAIU.id)).toBe('Desconectado');
    expect(selo(CONSERTO.id)).toBe('Em conserto');
    expect(selo(INSTAGRAM.id)).toBe('Pede para entrar');
  });

  it('o conserto leva à aba Conexão do WhatsApp e à tela do canal no login; em conserto não tem botão', async () => {
    const wrapper = await montar();
    const [caiu, login, conserto] = wrapper.findAll('[data-atencao]');
    await caiu.find('[data-resolver]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({
      name: 'settings_inbox_show',
      params: { inboxId: CAIU.id, tab: 'connection' },
    });
    expect(login.find('[data-resolver]').text()).toBe('Entrar no Instagram');
    await login.find('[data-resolver]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({
      name: 'settings_inbox_show',
      params: { inboxId: INSTAGRAM.id },
    });
    expect(conserto.find('[data-resolver]').exists()).toBe(false);
  });

  it('quem só vê os canais lê a quem pedir, sem botão de conserto, de adicionar ou de apagar', async () => {
    estado.funcao = 9;
    estado.permissoes = ['inbox_view'];
    const wrapper = await montar();
    const caiu = wrapper.find('[data-atencao="caiu"]');
    expect(caiu.find('[data-resolver]').exists()).toBe(false);
    expect(caiu.find('[data-sem-permissao]').text()).toBe(
      'Peça ao administrador da conta para resolver.'
    );
    expect(wrapper.find('[data-adicionar]').exists()).toBe(false);
    expect(wrapper.find('[data-mais-opcoes]').exists()).toBe(false);
  });

  it('a linha é um link só, sem botão dentro, e o nome aparece como foi escrito', async () => {
    estado.caixas = [{ ...OK, name: 'vendas SP' }];
    const wrapper = await montar();
    const link = wrapper.find('[data-abrir]');
    expect(link.find('button').exists()).toBe(false);
    expect(link.find('[data-nome]').text()).toBe('vendas SP');
    expect(wrapper.find('[data-precisa-atencao]').exists()).toBe(false);
  });

  it('o menu Mais opções abre pelo teclado e Esc fecha', async () => {
    const wrapper = await montar();
    const botao = wrapper.find(`[data-canal="${OK.id}"] [data-mais-opcoes]`);
    expect(botao.attributes('aria-haspopup')).toBe('menu');
    expect(botao.attributes('aria-label')).toBe(
      'Mais opções do canal Atendimento'
    );
    await botao.trigger('keydown', { key: 'ArrowDown' });
    await flushPromises();
    expect(botao.attributes('aria-expanded')).toBe('true');
    const menu = wrapper.find('[role="menu"]');
    await menu.trigger('keydown', { key: 'Escape' });
    expect(wrapper.find('[role="menu"]').exists()).toBe(false);
  });

  it('apagar o WhatsApp do celular oferece trocar de celular e pede o Entendi', async () => {
    const wrapper = await montar();
    await wrapper
      .find(`[data-canal="${OK.id}"] [data-mais-opcoes]`)
      .trigger('click');
    await wrapper.find('[data-apagar]').trigger('click');
    const janela = wrapper.find('[data-dialog]');
    expect(janela.text()).toContain('Apagar o canal Atendimento?');
    expect(janela.find('[data-trocar-celular]').text()).toContain(
      'Vai trocar de celular? Não precisa apagar.'
    );
    expect(janela.find('[data-vai-junto]').text()).toContain(
      'Todas as conversas deste canal'
    );
    const confirmar = janela.find('[data-confirmar]');
    expect(confirmar.attributes('disabled')).toBeDefined();

    await janela.find('[data-conectar-outro]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({
      name: 'settings_inbox_show',
      params: { inboxId: OK.id, tab: 'connection' },
    });
  });

  it('apagar outro canal não fala de celular; com Entendi marcado apaga e avisa', async () => {
    const wrapper = await montar();
    await wrapper
      .find(`[data-canal="${EMAIL.id}"] [data-mais-opcoes]`)
      .trigger('click');
    await wrapper.find('[data-apagar]').trigger('click');
    const janela = wrapper.find('[data-dialog]');
    expect(janela.find('[data-trocar-celular]').exists()).toBe(false);
    expect(janela.find('[data-vai-junto]').text()).not.toContain('modelos');
    await janela.find('[data-entendi] input').setValue(true);
    await janela.find('form').trigger('submit');
    await flushPromises();
    expect(alerta).toHaveBeenCalledWith(
      'Canal Contato apagado. As conversas dele somem do painel em alguns minutos.'
    );
    expect(wrapper.find(`[data-canal="${EMAIL.id}"]`).exists()).toBe(false);
  });

  it('se apagar falha, diz que nada foi apagado e deixa tentar de novo', async () => {
    estado.apaga = false;
    const wrapper = await montar();
    await wrapper
      .find(`[data-canal="${EMAIL.id}"] [data-mais-opcoes]`)
      .trigger('click');
    await wrapper.find('[data-apagar]').trigger('click');
    const janela = wrapper.find('[data-dialog]');
    await janela.find('[data-entendi] input').setValue(true);
    await janela.find('form').trigger('submit');
    await flushPromises();
    expect(janela.find('[data-erro]').text()).toContain('Nada foi apagado.');
    expect(janela.find('[data-confirmar]').attributes('disabled')).toBe(
      undefined
    );
    expect(alerta).not.toHaveBeenCalled();
  });

  it('sem canais: uma frase e Conectar meu WhatsApp, direto no WhatsApp do celular', async () => {
    estado.caixas = [];
    const wrapper = await montar();
    expect(wrapper.find('[data-vazio]').text()).toContain(
      'Você ainda não tem canais.'
    );
    await wrapper.find('[data-ligar-whatsapp]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'settings_inboxes_page_channel',
      params: { sub_page: 'whatsapp_api' },
    });
  });

  it('erro ao carregar não parece lista vazia e oferece carregar de novo', async () => {
    estado.caixas = [];
    estado.carrega = false;
    const wrapper = await montar();
    expect(wrapper.find('[data-vazio]').exists()).toBe(false);
    expect(wrapper.find('[data-erro-de-carga]').text()).toContain(
      'Isso não muda nada neles.'
    );
    estado.carrega = true;
    await wrapper.find('[data-carregar-de-novo]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-erro-de-carga]').exists()).toBe(false);
  });

  it('atualizar falha com a lista na tela: avisa que pode estar velha e deixa carregar de novo', async () => {
    estado.carrega = false;
    const wrapper = await montar();
    expect(wrapper.find('[data-seus-canais]').exists()).toBe(true);
    expect(wrapper.find('[data-lista-velha]').text()).toContain(
      'pode estar velho'
    );
    estado.carrega = true;
    await wrapper.find('[data-carregar-de-novo]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-lista-velha]').exists()).toBe(false);
  });

  it('a busca só aparece com 9 canais; sem resultado oferece Limpar busca', async () => {
    expect((await montar()).find('[data-busca]').exists()).toBe(false);
    estado.caixas = Array.from({ length: 9 }, (_, i) => ({
      ...EMAIL,
      id: 100 + i,
      name: `Canal ${i}`,
    }));
    const wrapper = await montar();
    await wrapper.find('[data-busca] input').setValue('xyz');
    expect(wrapper.find('[data-sem-resultado]').text()).toContain(
      'Nenhum canal com “xyz”.'
    );
    await wrapper.find('[data-limpar-busca]').trigger('click');
    expect(wrapper.findAll('[data-canal]').length).toBe(9);
  });
});
