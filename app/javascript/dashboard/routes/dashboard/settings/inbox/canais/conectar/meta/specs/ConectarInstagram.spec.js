import { mount, flushPromises } from '@vue/test-utils';
import instagramClient from 'dashboard/api/channel/instagramClient';
import ConectarInstagram from '../ConectarInstagram.vue';
import { criarLoja, destino, global } from './apoio';

// #3911 — Conectar o Instagram: o botão principal, os três passos numerados e cada volta do login que não conecta,
// com frase e saída na tela.

vi.mock('vue-i18n', async () => {
  const apoio = await import('./apoio');
  return {
    useI18n: () => ({ t: apoio.traduzir, locale: { value: 'pt_BR' } }),
    I18nT: apoio.I18nT,
  };
});

const { rota, replace } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_page_channel',
    params: { accountId: '7', sub_page: 'instagram' },
    query: {},
  },
  replace: vi.fn(),
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace }),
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
const estadoDaTela = wrapper =>
  wrapper.find('[data-conectar-instagram]').attributes('data-estado');

describe('ConectarInstagram', () => {
  const localOriginal = window.location;
  beforeEach(() => {
    rota.query = {};
    estado.papel = 'administrator';
    replace.mockClear();
    instagramClient.generateAuthorization.mockReset();
    delete window.location;
    window.location = { href: '' };
  });
  afterEach(() => {
    window.location = localOriginal;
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
      'Continuar com o Instagram'
    );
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

  it('o pedido que falha fica na tela, com o tentar de novo', async () => {
    instagramClient.generateAuthorization.mockRejectedValue(new Error('rede'));
    const wrapper = await montar();
    await wrapper.find('[data-continuar-com-o-instagram]').trigger('click');
    await flushPromises();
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
    expect(estadoDaTela(wrapper)).toBe('fora');
    expect(wrapper.find('[data-pedir-ajuda]').attributes('data-motivo')).toBe(
      'FORA'
    );
  });

  it('volta de quem tocou em Cancelar: frase, botão e o endereço limpo', async () => {
    rota.query = {
      error_type: 'authorization_error',
      code: '400',
      error_message: 'Authorization was denied',
    };
    const wrapper = await montar();
    expect(estadoDaTela(wrapper)).toBe('saiu');
    expect(wrapper.find('[data-saiu]').text()).toContain(
      'Você saiu do Instagram antes de permitir'
    );
    expect(replace).toHaveBeenCalledWith(
      expect.objectContaining({ query: {} })
    );
    await wrapper.find('[data-outros-casos]').trigger('click');
    expect(wrapper.find('[data-saiu]').text()).toContain(
      'Não é você quem cuida do perfil?'
    );
  });

  it('volta sem confirmação: os dois casos comuns', async () => {
    rota.query = { error_type: 'OAuthException', code: '400' };
    const wrapper = await montar();
    expect(estadoDaTela(wrapper)).toBe('nao-confirmou');
    const texto = wrapper.find('[data-nao-confirmou]').text();
    expect(texto).toContain('O perfil ainda é pessoal.');
    expect(texto).toContain('Uma permissão ficou desmarcada.');
  });

  it('limite do plano: quem administra vê o plano; os outros, a quem pedir', async () => {
    rota.query = { error_type: 'LimitExceeded', code: '402' };
    let wrapper = await montar();
    expect(estadoDaTela(wrapper)).toBe('limite');
    expect(destino(wrapper.find('[data-ver-o-plano]')).name).toBe(
      'billing_settings_index'
    );

    estado.papel = 'agent';
    rota.query = { error_type: 'LimitExceeded', code: '402' };
    wrapper = await montar();
    expect(wrapper.find('[data-ver-o-plano]').exists()).toBe(false);
    expect(wrapper.find('[data-limite]').text()).toContain(
      'peça a quem administra a conta'
    );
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
    rota.query = { de_novo: '1' };
    await montar();
    expect(instagramClient.generateAuthorization).toHaveBeenCalledTimes(1);
    expect(window.location.href).toBe('https://instagram.test/oauth');
  });
});
