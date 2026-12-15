import { mount, flushPromises } from '@vue/test-utils';
import ProntoDoInstagram from '../ProntoDoInstagram.vue';
import { INSTAGRAM, criarLoja, destino, global } from './apoio';

// #3911 — o Pronto do Instagram: o perfil, quem atende, um botão principal, o teste pelo Direct e o caminho no
// aplicativo quando o "oi" não chega.

vi.mock('vue-i18n', async () => {
  const apoio = await import('./apoio');
  return {
    useI18n: () => ({ t: apoio.traduzir, locale: { value: 'pt_BR' } }),
    I18nT: apoio.I18nT,
  };
});

const { rota } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_pronto',
    params: { accountId: '7', inbox_id: '61' },
    query: {},
  },
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));

const montar = async props => {
  const wrapper = mount(ProntoDoInstagram, {
    props: { caixa: INSTAGRAM, ...props },
    global: global(criarLoja({}), { MolduraDaJornada: false }),
  });
  await flushPromises();
  return wrapper;
};

describe('ProntoDoInstagram', () => {
  it('mostra o perfil, quem atende e leva às conversas do canal', async () => {
    const wrapper = await montar({ quemAtende: 'Ana Souza e Bruno Lima' });
    expect(wrapper.find('h1').text()).toBe(
      'Pronto. Seu Instagram já atende por aqui'
    );
    const resumo = wrapper.find('[data-resumo]').text();
    expect(resumo).toContain('@lojaexemplo');
    expect(wrapper.find('[data-quem]').text()).toContain(
      'Ana Souza e Bruno Lima'
    );
    expect(destino(wrapper.find('[data-ver-conversas]'))).toEqual({
      name: 'inbox_dashboard',
      params: { accountId: '7', inbox_id: 61 },
    });
    expect(wrapper.find('[data-conferir]').text()).toContain(
      'mandar um “oi” no Direct do @lojaexemplo'
    );
  });

  it('o "oi" que não chega abre o caminho no aplicativo e o suporte', async () => {
    const wrapper = await montar({ quemAtende: 'Ana Souza' });
    expect(wrapper.text()).not.toContain('Ferramentas conectadas');
    await wrapper.find('[data-nao-chegou]').trigger('click');
    const texto = wrapper.text();
    expect(texto).toContain('Mensagens e respostas aos stories');
    expect(texto).toContain('Ferramentas conectadas');
    expect(texto).toContain('Permitir acesso às mensagens');
    expect(wrapper.find('[data-pedir-ajuda]').attributes('data-motivo')).toBe(
      'TESTE'
    );
  });

  it('sem ninguém para atender, leva de volta a Quem atende', async () => {
    const wrapper = await montar({ semEquipe: true });
    expect(wrapper.find('[data-sem-equipe]').exists()).toBe(true);
    expect(destino(wrapper.find('[data-escolher-quem-atende]')).name).toBe(
      'settings_inboxes_quem_atende'
    );
    expect(wrapper.find('[data-outro-canal]').exists()).toBe(false);
  });
});
