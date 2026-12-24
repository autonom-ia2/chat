import { flushPromises, mount } from '@vue/test-utils';
import { reactive } from 'vue';
import { createI18n } from 'vue-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/conversaCanal.json';
import api from 'dashboard/api/comentarioDaConversa';
import { useAlert } from 'dashboard/composables';
import ComentarioNaConversa from '../ComentarioNaConversa.vue';

// Comentários na caixa (#2215): o cartão do comentário no topo da conversa. Os botões seguem o `pode` do servidor;
// apagar confirma citando o comentário; a falha deixa tudo como estava. Dados sintéticos.
vi.mock('dashboard/api/comentarioDaConversa', () => ({
  default: {
    get: vi.fn(),
    responder: vi.fn(),
    esconder: vi.fn(),
    apagar: vi.fn(),
  },
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
// #4093: o aviso de liberar tem os testes dele (FaltaLiberarInstagram.spec.js); aqui, quando aparece e com o quê.
vi.mock(
  'dashboard/routes/dashboard/campaigns/metaAds/comentariosIa/FaltaLiberarInstagram.vue',
  () => ({
    default: {
      name: 'FaltaLiberarInstagram',
      props: [
        'caixaId',
        'perfil',
        'motivo',
        'volta',
        'conexao',
        'liberou',
        'dentro',
        'empilha',
        'recolhe',
      ],
      emits: ['pediu'],
      template: '<div data-aviso-de-liberar />',
    },
  })
);
const route = reactive({ query: {} });
vi.mock('vue-router', () => ({
  useRoute: () => route,
  useRouter: () => ({
    replace: ({ query }) => {
      route.query = query;
    },
  }),
}));

const ok = (extra = {}) => ({
  data: {
    status: 'ok',
    comentario: {
      id: '18000000000000001',
      autor: '@cliente.exemplo',
      texto: 'Quanto custa?',
      quando: new Date().toISOString(),
      escondido: false,
      onde: 'post',
      ...extra,
    },
    pode: { responder: true, esconder: true, apagar: true },
  },
});

const montar = async (props = {}) => {
  const wrapper = mount(ComentarioNaConversa, {
    props: { conversationId: 22, inboxId: 7, ...props },
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: ptBR },
        }),
      ],
    },
  });
  await flushPromises();
  return wrapper;
};

const acoes = wrapper =>
  wrapper
    .findAll('[data-comentario-acao]')
    .map(b => b.attributes('data-comentario-acao'));

describe('ComentarioNaConversa', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    route.query = {};
  });

  it('mostra o comentário com as três ações', async () => {
    api.get.mockResolvedValue(ok());
    const wrapper = await montar();

    expect(api.get).toHaveBeenCalledWith(22);
    expect(wrapper.find('[data-comentario-texto]').text()).toBe(
      'Quanto custa?'
    );
    expect(wrapper.text()).toContain('Comentário no post');
    expect(acoes(wrapper)).toEqual(['responder', 'esconder', 'apagar']);
  });

  describe('com a pergunta da pessoa próxima abaixo (#4009)', () => {
    const LARGURA = window.innerWidth;
    const larguraDaJanela = largura => {
      window.innerWidth = largura;
    };
    afterEach(() => larguraDaJanela(LARGURA));

    it('no celular o comentário fica numa linha, e um toque abre o resto', async () => {
      larguraDaJanela(390);
      api.get.mockResolvedValue(ok());
      const wrapper = await montar({ comPergunta: true });

      const linha = wrapper.find('[data-comentario-alternar]');
      expect(linha.text()).toBe('Comentou: Quanto custa?');
      expect(acoes(wrapper)).toEqual([]);

      await linha.trigger('click');
      expect(acoes(wrapper)).toEqual(['responder', 'esconder', 'apagar']);

      const seta = wrapper.find('[data-comentario-alternar]');
      expect(seta.attributes('aria-expanded')).toBe('true');
      await seta.trigger('click');
      expect(acoes(wrapper)).toEqual([]);
      await wrapper.find('[data-comentario-alternar]').trigger('click');

      await wrapper.setProps({ conversationId: 23 });
      await flushPromises();
      expect(acoes(wrapper)).toEqual([]);
    });

    it('a pergunta que chega depois não fecha a resposta já começada', async () => {
      larguraDaJanela(390);
      api.get.mockResolvedValue(ok());
      const wrapper = await montar();
      await wrapper.find('[data-comentario-acao="responder"]').trigger('click');
      await wrapper.setProps({ comPergunta: true });

      expect(wrapper.find('textarea').exists()).toBe(true);
      expect(wrapper.find('[data-comentario-alternar]').exists()).toBe(false);
    });

    it('no computador continua aberto', async () => {
      larguraDaJanela(1440);
      api.get.mockResolvedValue(ok());
      const wrapper = await montar({ comPergunta: true });

      expect(wrapper.find('[data-comentario-alternar]').exists()).toBe(false);
      expect(acoes(wrapper)).toHaveLength(3);
    });
  });

  it('conversa que o servidor não reconhece (404): o cartão some', async () => {
    api.get.mockRejectedValue({ response: { status: 404 } });
    const wrapper = await montar();

    expect(wrapper.attributes('data-estado')).toBe('fora');
    expect(wrapper.classes()).toContain('hidden');
  });

  it('quem só lê vê o comentário, sem botões', async () => {
    const resposta = ok();
    resposta.data.pode = { responder: false, esconder: false, apagar: false };
    api.get.mockResolvedValue(resposta);
    const wrapper = await montar();

    expect(wrapper.find('[data-comentario-texto]').exists()).toBe(true);
    expect(acoes(wrapper)).toEqual([]);
  });

  it('quem atende sem poder apagar (#2517): responde e esconde, sem o botão Apagar', async () => {
    const resposta = ok();
    resposta.data.pode = { responder: true, esconder: true, apagar: false };
    api.get.mockResolvedValue(resposta);
    const wrapper = await montar();

    expect(acoes(wrapper)).toEqual(['responder', 'esconder']);
  });

  it('responde em público e mostra a resposta; o campo fecha só no sucesso', async () => {
    api.get.mockResolvedValue(ok());
    api.responder.mockRejectedValueOnce({
      response: { data: { error: 'meta_refused' } },
    });
    api.responder.mockResolvedValueOnce({
      data: { resposta: { texto: 'Te mandei no direct' } },
    });
    const wrapper = await montar();

    await wrapper.find('[data-comentario-acao="responder"]').trigger('click');
    await wrapper.find('textarea').setValue('Te mandei no direct');
    await wrapper.find('[data-comentario-escrever]').trigger('submit');
    await flushPromises();
    expect(wrapper.find('textarea').element.value).toBe('Te mandei no direct');
    expect(useAlert).toHaveBeenCalledWith(
      'Não deu para fazer no Instagram. Tente de novo.'
    );

    await wrapper.find('[data-comentario-escrever]').trigger('submit');
    await flushPromises();
    expect(api.responder).toHaveBeenLastCalledWith(22, 'Te mandei no direct');
    expect(wrapper.find('textarea').exists()).toBe(false);
    expect(wrapper.find('[data-comentario-resposta]').text()).toContain(
      'Te mandei no direct'
    );
  });

  it('esconde e mostra de novo', async () => {
    api.get.mockResolvedValue(ok());
    api.esconder.mockImplementation((_id, hidden) =>
      Promise.resolve({ data: { escondido: hidden } })
    );
    const wrapper = await montar();

    await wrapper.find('[data-comentario-acao="esconder"]').trigger('click');
    await flushPromises();
    expect(api.esconder).toHaveBeenCalledWith(22, true);
    expect(wrapper.find('[data-comentario-selo-escondido]').exists()).toBe(
      true
    );
    expect(acoes(wrapper)).toEqual(['mostrar', 'apagar']);

    await wrapper.find('[data-comentario-acao="mostrar"]').trigger('click');
    await flushPromises();
    expect(api.esconder).toHaveBeenLastCalledWith(22, false);
    expect(wrapper.find('[data-comentario-selo-escondido]').exists()).toBe(
      false
    );
  });

  it('apagar confirma citando o comentário e só então apaga', async () => {
    api.get.mockResolvedValue(ok());
    api.apagar.mockResolvedValue({ data: { status: 'apagado' } });
    const wrapper = await montar();

    await wrapper.find('[data-comentario-acao="apagar"]').trigger('click');
    expect(wrapper.find('[data-comentario-confirmar-apagar]').text()).toContain(
      'Apagar o comentário de @cliente.exemplo: «Quanto custa?»?'
    );
    expect(api.apagar).not.toHaveBeenCalled();

    await wrapper.find('[data-comentario-apagar]').trigger('click');
    await flushPromises();
    expect(api.apagar).toHaveBeenCalledWith(22);
    expect(wrapper.find('[data-comentario-apagado]').exists()).toBe(true);
    expect(acoes(wrapper)).toEqual([]);
  });

  it('trocar de conversa fecha a resposta escrita para o comentário anterior', async () => {
    api.get.mockResolvedValue(ok());
    const wrapper = await montar();

    await wrapper.find('[data-comentario-acao="responder"]').trigger('click');
    await wrapper.find('textarea').setValue('Para a conversa 22');
    await wrapper.setProps({ conversationId: 23 });
    await flushPromises();

    expect(api.get).toHaveBeenLastCalledWith(23);
    expect(wrapper.find('[data-comentario-escrever]').exists()).toBe(false);
    await wrapper.find('[data-comentario-acao="responder"]').trigger('click');
    expect(wrapper.find('textarea').element.value).toBe('');
  });

  it('apagar que falha deixa a confirmação aberta e o comentário na tela', async () => {
    api.get.mockResolvedValue(ok());
    api.apagar.mockRejectedValue({
      response: { data: { error: 'meta_unavailable' } },
    });
    const wrapper = await montar();

    await wrapper.find('[data-comentario-acao="apagar"]').trigger('click');
    await wrapper.find('[data-comentario-apagar]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-comentario-confirmar-apagar]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-comentario-apagado]').exists()).toBe(false);
  });

  it('comentário que sumiu do Instagram durante a ação vira apagado', async () => {
    api.get.mockResolvedValue(ok());
    api.esconder.mockRejectedValue({
      response: { data: { error: 'comment_not_found' } },
    });
    const wrapper = await montar();

    await wrapper.find('[data-comentario-acao="esconder"]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-comentario-apagado]').exists()).toBe(true);
  });

  it('sem permissão: o cartão dá lugar ao aviso de liberar, numa linha, e o login volta para esta conversa', async () => {
    api.get.mockResolvedValue({
      data: { status: 'needs_permission', reason: 'login' },
    });
    const wrapper = await montar();

    expect(wrapper.find('[data-comentario-na-conversa]').exists()).toBe(false);
    expect(
      wrapper.findComponent({ name: 'FaltaLiberarInstagram' }).props()
    ).toMatchObject({
      caixaId: 7,
      motivo: 'login',
      recolhe: '',
      conexao: '',
      volta: { purpose: 'conversa_comentario', conversation_id: '22' },
    });
  });

  it('o login venceu no meio: a ação recusada mostra o aviso de entrar (#4093)', async () => {
    api.get.mockResolvedValue(ok());
    const wrapper = await montar();
    api.get.mockResolvedValue({
      data: { status: 'needs_permission', reason: 'login' },
    });
    api.esconder.mockRejectedValue({
      response: { status: 422, data: { error: 'needs_permission' } },
    });
    await wrapper.find('[data-comentario-acao="esconder"]').trigger('click');
    await flushPromises();

    expect(
      wrapper.findComponent({ name: 'FaltaLiberarInstagram' }).props('motivo')
    ).toBe('login');
  });

  it('voltou do login sem conectar: o aviso desta conversa sabe, e o de outra não', async () => {
    route.query = { conexao: 'nao_deu' };
    api.get.mockResolvedValue({ data: { status: 'needs_permission' } });
    const wrapper = await montar();
    const aviso = () =>
      wrapper.findComponent({ name: 'FaltaLiberarInstagram' });
    expect(aviso().props('conexao')).toBe('nao_deu');

    await wrapper.setProps({ conversationId: 23 });
    await flushPromises();
    expect(aviso().props('conexao')).toBe('');
    expect(aviso().props('volta').conversation_id).toBe('23');
  });

  it('voltou do login e liberou: o comentário aparece, e o leitor de tela diz', async () => {
    route.query = { conexao: 'ok' };
    api.get.mockResolvedValue(ok());
    const wrapper = await montar();

    expect(wrapper.find('[data-comentario-texto]').exists()).toBe(true);
    expect(wrapper.find('.sr-only[role="status"]').text()).toBe(
      'Comentários liberados'
    );
  });

  it('Meta fora do ar: tentar de novo lê outra vez', async () => {
    api.get
      .mockRejectedValueOnce(new Error('rede'))
      .mockResolvedValueOnce(ok());
    const wrapper = await montar();

    expect(wrapper.attributes('data-estado')).toBe('meta_unavailable');
    await wrapper.find('button').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-comentario-texto]').exists()).toBe(true);
  });
});
