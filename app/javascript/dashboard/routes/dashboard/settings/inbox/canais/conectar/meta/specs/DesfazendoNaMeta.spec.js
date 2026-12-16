import { mount, flushPromises, enableAutoUnmount } from '@vue/test-utils';
import InboxesAPI from 'dashboard/api/inboxes';
import DesfazendoNaMeta from '../DesfazendoNaMeta.vue';
import {
  canalSaindo,
  esquecerCanalSaindo,
  marcarCanalSaindo,
} from '../canalSaindo';
import { INSTAGRAM, PAGINA, criarLoja, destino, global } from './apoio';

// #3911 — a espera do canal do perfil errado sendo apagado: segue sozinha para o Instagram até 3 min; depois, continua
// conferindo enquanto a tela está aberta e mostra o botão quando termina.

vi.mock('vue-i18n', async () => {
  const apoio = await import('./apoio');
  return {
    useI18n: () => ({ t: apoio.traduzir, locale: { value: 'pt_BR' } }),
    I18nT: apoio.I18nT,
  };
});

const { rota, replace } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_quem_atende',
    params: { accountId: '7', inbox_id: '61' },
    query: {},
  },
  replace: vi.fn(),
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace }),
}));
vi.mock('dashboard/api/inboxes', () => ({ default: { get: vi.fn() } }));

enableAutoUnmount(afterEach);

// A ordem importa: a lista da loja só se atualiza depois de sair da tela.
const ordem = [];
const lista = caixas =>
  InboxesAPI.get.mockResolvedValue({ data: { payload: caixas } });
const montar = async (caixa = INSTAGRAM) => {
  const wrapper = mount(DesfazendoNaMeta, {
    props: { saindo: canalSaindo(caixa.id) },
    global: global(criarLoja({}, { 'inboxes/get': () => ordem.push('loja') }), {
      MolduraDaJornada: false,
    }),
    attachTo: document.body,
  });
  await flushPromises();
  return wrapper;
};
const fase = wrapper =>
  wrapper.find('[data-desfazendo-na-meta]').attributes('data-fase');

describe('DesfazendoNaMeta', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    ordem.length = 0;
    replace.mockReset();
    replace.mockImplementation(() => {
      ordem.push('saiu');
      return Promise.resolve();
    });
    InboxesAPI.get.mockReset();
    marcarCanalSaindo(INSTAGRAM);
  });
  afterEach(() => {
    esquecerCanalSaindo(INSTAGRAM.id);
    vi.useRealTimers();
  });

  it('diz o que está fazendo, espera o canal sumir e abre o Instagram de novo', async () => {
    lista([INSTAGRAM]);
    const wrapper = await montar();
    expect(fase(wrapper)).toBe('saindo');
    expect(wrapper.find('h1').text()).toBe('Vamos entrar com o perfil certo');
    expect(wrapper.text()).toContain('Desfazendo a conexão do @lojaexemplo…');
    expect(replace).not.toHaveBeenCalled();
    lista([]);
    await vi.advanceTimersByTimeAsync(2000);
    expect(replace).toHaveBeenCalledTimes(1);
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inboxes_page_channel',
      params: { accountId: '7', sub_page: 'instagram' },
      query: { de_novo: '1' },
    });
    expect(ordem).toEqual(['saiu', 'loja']);
    expect(canalSaindo(INSTAGRAM.id)).toBeNull();
  });

  it('a lista que falha ou vem quebrada não conta como canal apagado', async () => {
    InboxesAPI.get.mockRejectedValueOnce(new Error('rede'));
    const wrapper = await montar();
    InboxesAPI.get.mockResolvedValue({ data: {} });
    await vi.advanceTimersByTimeAsync(2000);
    expect(fase(wrapper)).toBe('saindo');
    expect(replace).not.toHaveBeenCalled();
  });

  it('demora: avisa, continua conferindo e, quando termina, mostra o botão sem abrir o Instagram sozinha', async () => {
    lista([INSTAGRAM]);
    const wrapper = await montar();
    await vi.advanceTimersByTimeAsync(32000);
    expect(fase(wrapper)).toBe('demorando');
    expect(wrapper.text()).toContain(
      'Pode esperar aqui: quando terminar, o Instagram abre.'
    );
    await vi.advanceTimersByTimeAsync(3 * 60 * 1000);
    expect(fase(wrapper)).toBe('ainda');
    expect(wrapper.text()).toContain('esta tela avisa quando terminar');
    // Quem sai sabe como retomar a troca.
    const seSair = wrapper.find('[data-se-sair]').text();
    expect(seSair).toContain('o @lojaexemplo some da lista sozinho');
    // Cita a tela, não o botão: na lista vazia ele se chama "Usar outro canal".
    expect(seSair).toContain('em Canais de atendimento, conecte');
    expect(seSair).not.toContain('Adicionar canal');
    expect(destino(wrapper.find('[data-voltar-aos-canais]')).name).toBe(
      'settings_inbox_list'
    );
    expect(wrapper.find('[data-pedir-ajuda]').attributes('data-motivo')).toBe(
      'NAO_DESFEZ'
    );

    // Passou de 18 min: confere a cada minuto, e a promessa de avisar continua valendo.
    await vi.advanceTimersByTimeAsync(30 * 60 * 1000);
    const antes = InboxesAPI.get.mock.calls.length;
    await vi.advanceTimersByTimeAsync(60 * 1000);
    expect(InboxesAPI.get.mock.calls.length).toBe(antes + 1);

    lista([]);
    await vi.advanceTimersByTimeAsync(60 * 1000);
    expect(fase(wrapper)).toBe('saiu');
    expect(wrapper.text()).toContain('a conexão do @lojaexemplo foi desfeita');
    expect(wrapper.text()).toContain('Trocar de conta');
    expect(document.activeElement.textContent).toContain('foi desfeita');
    expect(replace).not.toHaveBeenCalled();
    const depois = InboxesAPI.get.mock.calls.length;
    await vi.advanceTimersByTimeAsync(5 * 60 * 1000);
    expect(InboxesAPI.get.mock.calls.length).toBe(depois);
    await wrapper.find('[data-entrar-de-novo]').trigger('click');
    expect(replace).toHaveBeenCalledWith(
      expect.objectContaining({ query: { de_novo: '1' } })
    );
  });

  it('a resposta que chega depois dos 3 min não abre o Instagram sozinha', async () => {
    lista([INSTAGRAM]);
    const wrapper = await montar();
    let responder;
    InboxesAPI.get.mockReturnValueOnce(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    await vi.advanceTimersByTimeAsync(3 * 60 * 1000 + 4000);
    responder({ data: { payload: [] } });
    await flushPromises();
    expect(replace).not.toHaveBeenCalled();
    expect(fase(wrapper)).toBe('saiu');
  });

  it('quem sai da tela no meio da consulta não é levado ao Instagram; ao voltar, a espera continua', async () => {
    let responder;
    InboxesAPI.get.mockReturnValueOnce(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const wrapper = await montar();
    wrapper.unmount();
    responder({ data: { payload: [] } });
    await flushPromises();
    await vi.advanceTimersByTimeAsync(60 * 1000);
    expect(replace).not.toHaveBeenCalled();
    expect(InboxesAPI.get).toHaveBeenCalledTimes(1);

    lista([INSTAGRAM]);
    const outra = await montar();
    expect(fase(outra)).toBe('demorando');
  });

  it('recarregar a página no meio da espera não perde a marca', async () => {
    vi.resetModules();
    const depoisDoF5 = await import('../canalSaindo');
    expect(depoisDoF5.canalSaindo(INSTAGRAM.id)).toMatchObject({
      caixa: { id: 61, provider_name: 'lojaexemplo' },
      saiu: false,
    });
  });

  it('Facebook: a conexão desfeita volta ao começo, mesmo depois de 3 min (nenhuma janela abre sozinha)', async () => {
    marcarCanalSaindo(PAGINA);
    lista([PAGINA]);
    const wrapper = await montar(PAGINA);
    expect(wrapper.text()).toContain('Desfazendo a conexão da Página Loja');
    await vi.advanceTimersByTimeAsync(4 * 60 * 1000);
    expect(fase(wrapper)).toBe('ainda');
    expect(replace).not.toHaveBeenCalled();
    lista([]);
    await vi.advanceTimersByTimeAsync(60 * 1000);
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inboxes_page_channel',
      params: { accountId: '7', sub_page: 'facebook' },
      query: { de_novo: '1' },
    });
    esquecerCanalSaindo(PAGINA.id);
  });
});
