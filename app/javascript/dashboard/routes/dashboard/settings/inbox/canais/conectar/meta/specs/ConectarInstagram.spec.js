import { mount, flushPromises } from '@vue/test-utils';
import instagramClient from 'dashboard/api/channel/instagramClient';
import ConectarInstagram from '../ConectarInstagram.vue';
import { INSTAGRAM, criarLoja, destino, global } from './apoio';

// #3911 — Conectar o Instagram: o botão principal, os três passos numerados e cada volta do login que não conecta,
// com frase e saída na tela.

vi.mock('vue-i18n', async () => {
  const apoio = await import('./apoio');
  return {
    useI18n: () => ({ t: apoio.traduzir, locale: { value: 'pt_BR' } }),
    I18nT: apoio.I18nT,
  };
});

const { rota } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_page_channel',
    params: { accountId: '7', sub_page: 'instagram' },
    query: {},
  },
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));
vi.mock('dashboard/api/channel/instagramClient', () => ({
  default: { generateAuthorization: vi.fn() },
}));

const estado = {};
const montar = async (props = {}) => {
  const wrapper = mount(ConectarInstagram, {
    props,
    global: global(criarLoja(estado)),
  });
  await flushPromises();
  return wrapper;
};
// A volta do login chega no endereço: a tela lê de lá (e não do roteador), para consumir o sinal uma vez só.
const voltarCom = sinais => {
  window.location.href = `http://localhost/?${new URLSearchParams(sinais)}`;
};
const estadoDaTela = wrapper =>
  wrapper.find('[data-conectar-instagram]').attributes('data-estado');

describe('ConectarInstagram', () => {
  const localOriginal = window.location;
  let trocarEndereco;
  beforeEach(() => {
    estado.papel = 'administrator';
    estado.caixas = [];
    trocarEndereco = vi.spyOn(window.history, 'replaceState');
    instagramClient.generateAuthorization.mockReset();
    delete window.location;
    window.location = { href: 'http://localhost/' };
  });
  afterEach(() => {
    window.location = localOriginal;
    trocarEndereco.mockRestore();
    vi.useRealTimers();
  });

  it('mostra os passos numerados (nada de ✓ antes de fazer) e o botão', async () => {
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe(
      'Conecte o Instagram da sua empresa'
    );
    const passos = wrapper.findAll('[data-o-que-acontece] li');
    expect(passos.map(passo => passo.find('span').text())).toEqual([
      '1',
      '2',
      '3',
    ]);
    expect(passos[1].text()).toContain(
      'Confira se o nome no alto é o do perfil da empresa'
    );
    expect(
      wrapper.find('[data-o-que-acontece] .i-lucide-circle-check').exists()
    ).toBe(false);
    expect(wrapper.find('[data-continuar-com-o-instagram]').text()).toBe(
      'Entrar no Instagram'
    );
    expect(wrapper.find('[data-ja-tem]').exists()).toBe(false);
    expect(wrapper.find('[data-o-que-libera]').exists()).toBe(false);
    await wrapper.find('[data-ver-o-que-libera]').trigger('click');
    expect(wrapper.find('[data-o-que-libera]').text()).toContain(
      'Não publicamos nada no perfil'
    );
  });

  it('o toque leva a página para o Instagram', async () => {
    instagramClient.generateAuthorization.mockResolvedValue({
      data: { url: 'https://instagram.test/oauth' },
    });
    const wrapper = await montar();
    await wrapper.find('[data-continuar-com-o-instagram]').trigger('click');
    await flushPromises();
    expect(window.location.href).toBe('https://instagram.test/oauth');
  });

  it('a Meta lenta: tenta de novo sozinho, avisando, e abre na segunda vez', async () => {
    vi.useFakeTimers();
    instagramClient.generateAuthorization
      .mockRejectedValueOnce(new Error('rede'))
      .mockResolvedValueOnce({ data: { url: 'https://instagram.test/oauth' } });
    const wrapper = await montar();
    await wrapper.find('[data-continuar-com-o-instagram]').trigger('click');
    await flushPromises();
    expect(estadoDaTela(wrapper)).toBe('abrindo');
    expect(wrapper.find('[data-tentando-de-novo]').text()).toBe(
      'O Instagram demorou. Tentando de novo…'
    );
    await vi.advanceTimersByTimeAsync(1500);
    await flushPromises();
    expect(instagramClient.generateAuthorization).toHaveBeenCalledTimes(2);
    expect(window.location.href).toBe('https://instagram.test/oauth');
  });

  it('o pedido que falha três vezes fica na tela, com o tentar de novo', async () => {
    vi.useFakeTimers();
    instagramClient.generateAuthorization.mockRejectedValue(new Error('rede'));
    const wrapper = await montar();
    await wrapper.find('[data-continuar-com-o-instagram]').trigger('click');
    await vi.advanceTimersByTimeAsync(5000);
    await flushPromises();
    expect(instagramClient.generateAuthorization).toHaveBeenCalledTimes(3);
    expect(estadoDaTela(wrapper)).toBe('nao-abriu');
    expect(wrapper.find('[data-nao-abriu]').text()).toContain(
      'O Instagram não abriu'
    );
    expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(true);
  });

  it('o servidor que recusa (forbidden) mostra o conectar pausado', async () => {
    instagramClient.generateAuthorization.mockRejectedValue({
      response: { data: { error_code: 'forbidden' } },
    });
    const wrapper = await montar();
    await wrapper.find('[data-continuar-com-o-instagram]').trigger('click');
    await flushPromises();
    expect(instagramClient.generateAuthorization).toHaveBeenCalledTimes(1);
    expect(estadoDaTela(wrapper)).toBe('fora');
    expect(wrapper.find('[data-pedir-ajuda]').attributes('data-motivo')).toBe(
      'FORA'
    );
  });

  it('volta de quem tocou em Cancelar: frase, botão e o endereço limpo', async () => {
    voltarCom({
      error_type: 'authorization_error',
      code: '400',
      error_message: 'Authorization was denied',
    });
    const wrapper = await montar();
    expect(estadoDaTela(wrapper)).toBe('saiu');
    expect(wrapper.find('[data-saiu]').text()).toContain(
      'Você saiu do Instagram antes de permitir'
    );
    // Pela história do navegador, sem o roteador: a página não remonta e a frase fica na tela.
    expect(trocarEndereco).toHaveBeenCalledWith(
      expect.objectContaining({ current: '/' }),
      '',
      '/'
    );
    await wrapper.find('[data-outros-casos]').trigger('click');
    expect(wrapper.find('[data-saiu]').text()).toContain(
      'Não é você quem cuida do perfil?'
    );
  });

  it('volta sem confirmação: os dois casos comuns', async () => {
    voltarCom({ error_type: 'OAuthException', code: '400' });
    const wrapper = await montar();
    expect(estadoDaTela(wrapper)).toBe('nao-confirmou');
    const texto = wrapper.find('[data-nao-confirmou]').text();
    expect(texto).toContain('O perfil ainda é pessoal.');
    expect(texto).toContain('Uma permissão ficou desmarcada.');
  });

  it('limite do plano: quem administra vê o plano; os outros, a quem pedir', async () => {
    voltarCom({ error_type: 'LimitExceeded', code: '402' });
    let wrapper = await montar();
    expect(estadoDaTela(wrapper)).toBe('limite');
    expect(destino(wrapper.find('[data-ver-o-plano]')).name).toBe(
      'billing_settings_index'
    );

    estado.papel = 'agent';
    voltarCom({ error_type: 'LimitExceeded', code: '402' });
    wrapper = await montar();
    expect(wrapper.find('[data-ver-o-plano]').exists()).toBe(false);
    expect(wrapper.find('[data-limite]').text()).toContain(
      'peça a quem administra a conta'
    );
  });

  it('já tem um Instagram aqui: diz que entrar com o mesmo só refaz a conexão e leva ao canal', async () => {
    estado.caixas = [INSTAGRAM, { id: 9, channel_type: 'Channel::Email' }];
    const wrapper = await montar();
    expect(wrapper.find('[data-ja-tem]').text()).toContain(
      'Você já tem o @lojaexemplo conectado aqui'
    );
    expect(wrapper.find('[data-ja-tem]').text()).toContain(
      'Entrar com o mesmo só refaz a conexão'
    );
    expect(destino(wrapper.find('[data-ver-o-canal]'))).toEqual({
      name: 'settings_inbox_show',
      params: { accountId: '7', inboxId: 61 },
    });
  });

  it('fora do ar: sem botão do Instagram', async () => {
    const wrapper = await montar({ foraDoAr: true });
    expect(estadoDaTela(wrapper)).toBe('fora');
    expect(wrapper.find('[data-continuar-com-o-instagram]').exists()).toBe(
      false
    );
  });

  it('vindo de "Não é este perfil?", vai direto para o Instagram', async () => {
    instagramClient.generateAuthorization.mockResolvedValue({
      data: { url: 'https://instagram.test/oauth' },
    });
    voltarCom({ de_novo: '1' });
    await montar();
    expect(instagramClient.generateAuthorization).toHaveBeenCalledTimes(1);
    expect(window.location.href).toBe('https://instagram.test/oauth');
  });
});
