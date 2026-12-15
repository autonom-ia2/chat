import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import CanaisDeAtendimentoPage from '../CanaisDeAtendimentoPage.vue';
import ptBR from 'dashboard/i18n/locale/pt_BR/canaisDeAtendimento.json';

// #3614 — a lista nova de Canais de atendimento: o topo diz a situação e o que fazer primeiro, o conserto leva ao lugar certo, quem não
// pode mexer vê a quem pedir, e apagar diz o que se perde.

// Os textos de verdade do catálogo pt_BR.
// Com o terceiro argumento (quantidade), escolhe a forma "um | vários" como o vue-i18n.
const traduzir = (chave, valores = {}, quantidade = undefined) => {
  const achado = chave.split('.').reduce((no, parte) => no?.[parte], ptBR);
  if (typeof achado !== 'string') return chave;
  const formas = achado.split(' | ');
  const texto =
    quantidade === undefined || formas.length === 1
      ? achado
      : formas[quantidade === 1 ? 0 : formas.length - 1];
  return Object.entries(valores).reduce(
    (resultado, [nome, valor]) => resultado.split(`{${nome}}`).join(valor),
    texto
  );
};

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }),
}));

const push = vi.fn();
const replace = vi.fn();
const rota = { params: { accountId: '1' }, query: {} };
vi.mock('vue-router', () => ({
  useRouter: () => ({ push, replace }),
  useRoute: () => rota,
}));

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
const OFICIAL = {
  id: 6,
  name: 'WhatsApp da loja',
  channel_type: 'Channel::Whatsapp',
  phone_number: '+5511933334444',
  reauthorization_required: true,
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
  pessoas: [],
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
      getCurrentUserID: () => 99,
      'agents/getAgents': () => estado.pessoas,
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
      'agents/get': () => {},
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
    estado.pessoas = [];
    push.mockClear();
    replace.mockClear();
    alerta.mockClear();
  });

  it('o topo diz a situação numa frase; os canais com problema vêm primeiro, cada um uma vez', async () => {
    const wrapper = await montar();
    const topo = wrapper.find('[data-resumo]');
    expect(topo.find('h1').text()).toBe('2 canais precisam de você');
    expect(topo.find('[data-resumo-recebendo]').text()).toBe(
      'Os outros 2 canais estão funcionando.'
    );
    expect(topo.find('[data-resumo-consertando]').text()).toBe(
      'Além desses, 1 está em conserto pela nossa equipe.'
    );
    const ids = wrapper
      .findAll('[data-canal]')
      .map(c => c.attributes('data-canal'));
    expect(ids).toEqual(['2', '4', '3', '1', '5']);
    const [caiu, login, conserto] = wrapper.findAll('[data-atencao]');
    expect(caiu.find('[data-frase]').text()).toBe(
      'Caiu há 2 horas. As mensagens novas não estão chegando.'
    );
    expect(login.find('[data-frase]').text()).toBe(
      'O Instagram pediu para entrar de novo nesta conta. Até lá, as mensagens novas não chegam.'
    );
    expect(conserto.find('[data-frase]').text()).toBe(
      'Estamos consertando a conexão. Você não precisa fazer nada.'
    );
  });

  it('quem chega por um link de canal apagado lê que ele não existe mais', async () => {
    estado.caixas = [OK];
    const semAviso = await montar();
    expect(semAviso.find('[data-canal-sumiu]').exists()).toBe(false);
    expect(replace).not.toHaveBeenCalled();
    rota.query = { aviso: 'canal-sumiu', outra: '1' };
    const wrapper = await montar();
    rota.query = {};
    expect(wrapper.find('[data-canal-sumiu]').text()).toContain(
      traduzir('CANAIS_DE_ATENDIMENTO.CANAL_SUMIU.TITULO')
    );
    // Recarregar não mostra de novo: só o aviso sai do endereço.
    expect(replace).toHaveBeenCalledWith({ query: { outra: '1' } });
  });

  // #3910: quem só vê os canais e abriu um endereço de adicionar ou conectar chega aqui e lê a quem pedir.
  it('só ver, vindo de um endereço da jornada: o aviso diz a quem pedir e fecha no X', async () => {
    estado.funcao = 9;
    estado.permissoes = ['inbox_view'];
    estado.pessoas = [
      { id: 1, role: 'administrator', available_name: 'Ana Souza' },
    ];
    rota.query = { aviso: 'so-ver' };
    const wrapper = await montar();
    rota.query = {};
    expect(wrapper.find('[data-so-ver]').text()).toContain(
      'Peça a Ana Souza: quem administra conecta o canal'
    );
    expect(replace).toHaveBeenCalledWith({ query: {} });
    await wrapper.find('[data-fechar-so-ver]').trigger('click');
    expect(wrapper.find('[data-so-ver]').exists()).toBe(false);
  });

  it('quem pode adicionar não vê o aviso de só ver', async () => {
    rota.query = { aviso: 'so-ver' };
    const wrapper = await montar();
    rota.query = {};
    expect(wrapper.find('[data-so-ver]').exists()).toBe(false);
  });

  it('tudo funcionando: o topo diz só isso e o Adicionar canal é a ação principal', async () => {
    estado.caixas = [OK, EMAIL];
    const wrapper = await montar();
    expect(wrapper.find('[data-resumo] h1').text()).toBe(
      'Seus 2 canais estão recebendo mensagens'
    );
    expect(wrapper.find('[data-atencao]').exists()).toBe(false);
    expect(wrapper.find('[data-comece-por-aqui]').exists()).toBe(false);
    await wrapper.find('[data-adicionar]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({ name: 'settings_inbox_new' });
  });

  it('cada linha tem um selo com texto do estado', async () => {
    const wrapper = await montar();
    const selo = id =>
      wrapper.find(`[data-canal="${id}"] [data-selo]`).text().trim();
    expect(selo(OK.id)).toBe('Funcionando');
    expect(selo(CAIU.id)).toBe('Desconectado');
    expect(selo(CONSERTO.id)).toBe('Em conserto');
    expect(selo(INSTAGRAM.id)).toBe('Precisa entrar de novo');
  });

  it('Comece por aqui traz o canal mais urgente; o cartão dele não repete o botão', async () => {
    const wrapper = await montar();
    const comece = wrapper.find('[data-comece-por-aqui]');
    expect(comece.text()).toContain('Loja Centro');
    expect(comece.find('[data-comece-frase]').text()).toBe(
      'Caiu há 2 horas. As mensagens novas não estão chegando.'
    );
    await comece.find('[data-comece-resolver]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({
      name: 'settings_inbox_show',
      params: { inboxId: CAIU.id, tab: 'connection' },
    });
    expect(
      wrapper.find(`[data-canal="${CAIU.id}"] [data-resolver]`).exists()
    ).toBe(false);
    // Tocar no cartão leva ao mesmo lugar do conserto.
    expect(
      JSON.parse(
        wrapper
          .find(`[data-canal="${CAIU.id}"] [data-abrir]`)
          .attributes('data-to')
      )
    ).toEqual({
      name: 'settings_inbox_show',
      params: { inboxId: CAIU.id, tab: 'connection' },
    });
  });

  it('o conserto do cartão leva à tela do canal no login; em conserto não tem botão', async () => {
    const wrapper = await montar();
    const login = wrapper.find(`[data-canal="${INSTAGRAM.id}"]`);
    expect(login.find('[data-resolver]').text()).toBe('Entrar no Instagram');
    await login.find('[data-resolver]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({
      name: 'settings_inbox_show',
      params: { inboxId: INSTAGRAM.id },
    });
    expect(
      wrapper.find(`[data-canal="${CONSERTO.id}"] [data-resolver]`).exists()
    ).toBe(false);
  });

  // #3794: com administrador na conta, a faixa diz o nome dele, como o topo da tela do canal.
  it('quem só vê os canais lê o nome de quem resolve, na faixa', async () => {
    estado.funcao = 9;
    estado.permissoes = ['inbox_view'];
    estado.pessoas = [
      { id: 1, role: 'administrator', available_name: 'Ana Souza' },
      { id: 2, role: 'agent', available_name: 'Bruno Lima' },
    ];
    const wrapper = await montar();
    expect(wrapper.find('[data-sem-permissao-geral]').text()).toBe(
      'Quem resolve é Ana Souza. Avise: quem resolve vê este mesmo aviso aqui.'
    );
  });

  it('quem só vê os canais lê a quem pedir uma vez, na faixa, sem botão de conserto, de adicionar ou de apagar', async () => {
    estado.funcao = 9;
    estado.permissoes = ['inbox_view'];
    const wrapper = await montar();
    const caiu = wrapper.find('[data-atencao="caiu"]');
    expect(caiu.find('[data-resolver]').exists()).toBe(false);
    expect(wrapper.findAll('[data-sem-permissao]')).toHaveLength(0);
    expect(wrapper.find('[data-sem-permissao-geral]').text()).toBe(
      'Quem resolve é quem cuida da conta na sua empresa. Avise essa pessoa: ela vê este mesmo aviso aqui.'
    );
    expect(wrapper.find('[data-resumo] h1').text()).toBe(
      '2 canais precisam de atenção'
    );
    expect(wrapper.find('[data-comece-por-aqui]').exists()).toBe(false);
    expect(wrapper.find('[data-adicionar]').exists()).toBe(false);
    expect(wrapper.find('[data-mais-opcoes]').exists()).toBe(false);
  });

  it('o cartão abre pelo link, sem botão dentro dele, e o nome aparece como foi escrito', async () => {
    estado.caixas = [{ ...OK, name: 'vendas SP' }];
    const wrapper = await montar();
    const cartao = wrapper.find(`[data-canal="${OK.id}"]`);
    const link = cartao.find('[data-abrir]');
    expect(link.find('button').exists()).toBe(false);
    expect(JSON.parse(link.attributes('data-to'))).toEqual({
      name: 'settings_inbox_show',
      params: { inboxId: OK.id },
    });
    expect(link.attributes('aria-labelledby')).toBe(
      `canal-${OK.id}-nome canal-${OK.id}-tipo canal-${OK.id}-selo`
    );
    expect(cartao.find('[data-nome]').text()).toBe('vendas SP');
  });

  it('o número do canal aparece com a bandeira e sem o DDI; o leitor de tela ouve o país', async () => {
    estado.caixas = [{ ...OK, name: '5511900001111' }];
    const wrapper = await montar();
    const nome = wrapper.find(`[data-canal="${OK.id}"] [data-nome]`);
    expect(nome.find('[data-pais="BR"]').exists()).toBe(true);
    expect(nome.find('[data-nome-do-pais]').text()).toBe('Brasil');
    expect(nome.text()).toBe('Brasil (11) 90000-1111');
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
      'Vai trocar de celular ou de número? Não precisa apagar.'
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

  it('apagar um canal com problema oferece antes o conserto, que leva à tela do canal', async () => {
    const wrapper = await montar();
    await wrapper
      .find(`[data-canal="${INSTAGRAM.id}"] [data-mais-opcoes]`)
      .trigger('click');
    await wrapper.find('[data-apagar]').trigger('click');
    const janela = wrapper.find('[data-dialog]');
    expect(janela.find('[data-consertar-em-vez]').text()).toContain(
      'Está com problema? Não precisa apagar.'
    );
    expect(janela.find('[data-marque]').exists()).toBe(true);
    await janela.find('[data-consertar]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({
      name: 'settings_inbox_show',
      params: { inboxId: INSTAGRAM.id },
    });
  });

  it('apagar o WhatsApp do celular que caiu oferece conectar de novo, não trocar de celular', async () => {
    const wrapper = await montar();
    await wrapper
      .find(`[data-canal="${CAIU.id}"] [data-mais-opcoes]`)
      .trigger('click');
    await wrapper.find('[data-apagar]').trigger('click');
    const janela = wrapper.find('[data-dialog]');
    expect(janela.find('[data-trocar-celular]').exists()).toBe(false);
    expect(janela.find('[data-consertar-em-vez]').text()).toContain(
      'Está com problema? Não precisa apagar.'
    );
    await janela.find('[data-consertar]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({
      name: 'settings_inbox_show',
      params: { inboxId: CAIU.id, tab: 'connection' },
    });
  });

  it('WhatsApp oficial pedindo login: quem tem integrações entra de novo; quem não tem vê a quem pedir', async () => {
    estado.caixas = [OK, OFICIAL];
    const admin = await montar();
    expect(admin.find('[data-comece-por-aqui]').text()).toContain(
      'Entrar no Facebook'
    );
    admin.unmount();

    estado.funcao = 9;
    estado.permissoes = ['inbox_view', 'integration_manage'];
    const integracoes = await montar();
    expect(integracoes.find('[data-comece-por-aqui]').text()).toContain(
      'Entrar no Facebook'
    );
    integracoes.unmount();

    // Mexe nos canais, mas não nas integrações: o cartão do oficial diz a quem pedir.
    estado.permissoes = ['inbox_view', 'inbox_manage'];
    const soVe = await montar();
    expect(soVe.find('[data-comece-por-aqui]').exists()).toBe(false);
    const cartao = soVe.find(`[data-canal="${OFICIAL.id}"]`);
    expect(cartao.find('[data-resolver]').exists()).toBe(false);
    expect(cartao.find('[data-sem-permissao]').exists()).toBe(true);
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

  it('sem canais: o topo convida a conectar o WhatsApp, direto no WhatsApp do celular', async () => {
    estado.caixas = [];
    const wrapper = await montar();
    expect(wrapper.find('[data-vazio] h1').text()).toBe(
      'Conecte seu primeiro canal'
    );
    await wrapper.find('[data-outro-canal]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({ name: 'settings_inbox_new' });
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
    // #3832: com a lista sem carregar, "Adicionar canal" não disputa com "Carregar de novo".
    expect(wrapper.find('[data-erro-de-carga] [data-adicionar]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-erro-de-carga]').text()).toContain(
      'Nada foi mexido nos seus canais'
    );
    expect(wrapper.find('[data-erro-de-carga]').text()).not.toContain('Ajuda');
    expect(wrapper.find('[data-pedir-ajuda]').exists()).toBe(false);
    await wrapper.find('[data-carregar-de-novo]').trigger('click');
    await flushPromises();
    // #3731: na segunda falha, o caminho até a equipe fica ali mesmo, sem mandar procurar no menu.
    const erro = wrapper.find('[data-erro-de-carga]');
    expect(erro.text()).toContain('A nossa equipe resolve para você');
    expect(erro.find('[data-pedir-ajuda]').text()).toContain(
      'Pedir ajuda ao suporte'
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
      'pode estar desatualizado'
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
