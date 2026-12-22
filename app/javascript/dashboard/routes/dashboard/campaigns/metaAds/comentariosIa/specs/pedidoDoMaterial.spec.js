import { flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import en from 'dashboard/i18n/locale/en/metaAdsComentariosIa.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import CuidarDono from '../CuidarDono.vue';
import CuidarLigado from '../CuidarLigado.vue';
import { painelDoCuidado } from './painelDoCuidado';

// #4039: quem pediu o material do post a um cuidado que só responde no comentário fica em "Esperando você", com o porquê e o botão
// que leva a ligar o privado.
vi.mock('vue-router', () => ({
  useRouter: () => ({
    push: vi.fn(),
    replace: vi.fn(),
    resolve: ({ path }) => ({ fullPath: path }),
  }),
  useRoute: () => ({ path: '/cuidar', params: {}, query: {} }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
    isCloudFeatureEnabled: () => false,
  }),
}));
vi.mock('dashboard/composables/useCanManage', () => ({
  usePermissionGranted: () => ({ value: true }),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: { value: true } }),
}));
vi.mock(
  'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada',
  () => ({
    usePermissoesDaJornada: () => ({ podeConectarCanal: { value: true } }),
  })
);

const pediu = (id, extra = {}) => ({
  id,
  kind: 'material',
  network: 'instagram',
  author: `pessoa_${id}`,
  text: 'TIME',
  created_time: '2026-12-22T10:00:00Z',
  can_send_private: false,
  can_turn_on_private: true,
  ...extra,
});
const global = locale => ({
  plugins: [
    createI18n({ legacy: false, locale, messages: { pt_BR: ptBR, en } }),
  ],
  stubs: { 'router-link': { template: '<a><slot /></a>' } },
});
const montar = (to_see, { data, props, locale = 'pt_BR' } = {}) =>
  mount(CuidarLigado, {
    props: {
      data: painelDoCuidado({
        care: 'on',
        modes: ['comment'],
        to_see,
        ...data,
      }),
      canManage: true,
      ...props,
    },
    global: global(locale),
  });
const ligar = wrapper => wrapper.findAll('[data-ia-turn-on-private]');
const linhas = wrapper => wrapper.findAll('[data-ia-to-see-row]');

describe('quem pediu o material a um cuidado que só responde no comentário (#4039)', () => {
  it('uma pessoa: o cartão diz o porquê e leva a ligar o privado', async () => {
    const wrapper = montar([pediu('1')]);

    expect(linhas(wrapper)[0].text()).toContain(
      'Pediu o material. Este cuidado não manda no privado.'
    );
    expect(wrapper.find('[data-ia-material-all]').exists()).toBe(false);
    expect(ligar(wrapper)).toHaveLength(1);
    expect(ligar(wrapper)[0].text()).toBe('Ligar o envio no privado');
    expect(wrapper.find('[data-ia-private-none]').exists()).toBe(false);

    await ligar(wrapper)[0].trigger('click');
    expect(wrapper.emitted('change')).toEqual([['private']]);
  });

  it.each([
    ['pt_BR', '3 pessoas pediram o material'],
    ['en', '3 people asked for the material'],
  ])(
    '%s: várias pessoas, um botão só, e a lista recolhida',
    async (locale, titulo) => {
      const wrapper = montar(
        [
          pediu('1'),
          pediu('2'),
          pediu('3'),
          pediu('4', { kind: 'complaint', can_turn_on_private: false }),
        ],
        { locale }
      );

      expect(wrapper.find('[data-ia-material-all]').text()).toContain(titulo);
      expect(ligar(wrapper)).toHaveLength(1);
      expect(linhas(wrapper)).toHaveLength(1);

      const ver = wrapper.find('[data-ia-material-see]');
      expect(ver.attributes('aria-expanded')).toBe('false');
      await ver.trigger('click');
      expect(ver.attributes('aria-expanded')).toBe('true');
      expect(linhas(wrapper)).toHaveLength(4);
      expect(wrapper.findAll('[data-ia-reason]')).toHaveLength(1);
    }
  );

  it('onde ligar o privado não resolve, manda responder no comentário', () => {
    const wrapper = montar([pediu('1', { can_turn_on_private: false })], {
      props: { canReply: true },
    });

    expect(ligar(wrapper)).toHaveLength(0);
    expect(wrapper.find('[data-ia-private-none]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-material-none]').text()).toContain(
      'Esta rede ainda não deixa mandar.'
    );
    expect(wrapper.find('[data-ia-reply-comment]').text()).toBe(
      'Responder no post'
    );
  });

  it('quem não pode mudar o cuidado lê o porquê e a quem pedir, sem botão', () => {
    const wrapper = montar([pediu('1'), pediu('2')], {
      props: { canManage: false },
    });

    expect(ligar(wrapper)).toHaveLength(0);
    expect(wrapper.find('[data-ia-material-all]').exists()).toBe(false);
    expect(wrapper.findAll('[data-ia-reason]')).toHaveLength(2);
    expect(wrapper.find('[data-ia-material-ask]').text()).toContain(
      'Peça a quem cuida da conta.'
    );
  });

  it.each([
    [true, 'Toque em “Voltar a cuidar” para poder mandar.'],
    [false, 'Pediu o material e ainda não recebeu.'],
  ])(
    'com o privado ligado e o cuidado pausado, não diz que não dá (pode mudar: %s)',
    (canManage, texto) => {
      const wrapper = montar(
        [pediu('1', { kind: 'material_paused', can_turn_on_private: false })],
        {
          data: { care: 'paused', modes: ['comment', 'private'] },
          props: { canManage },
        }
      );

      expect(wrapper.find('[data-ia-reason]').text()).toContain(texto);
      expect(wrapper.find('[data-ia-reason]').text().includes('Voltar')).toBe(
        canManage
      );
      expect(wrapper.find('[data-ia-private-none]').exists()).toBe(false);
      expect(wrapper.find('[data-ia-material-none]').exists()).toBe(false);
    }
  );

  it('ligado o privado, o cartão oferece "Chamar no privado"', () => {
    const wrapper = montar(
      [
        pediu('1', {
          kind: 'material_pending',
          can_send_private: true,
          can_turn_on_private: false,
        }),
      ],
      { data: { modes: ['comment', 'private'] } }
    );

    expect(linhas(wrapper)[0].text()).toContain(
      'Pediu o material e ainda não recebeu.'
    );
    expect(wrapper.find('[data-ia-send-private]').text()).toBe(
      'Chamar no privado'
    );
    expect(ligar(wrapper)).toHaveLength(0);
  });

  it('passados os 7 dias, diz que o privado não sai mais', () => {
    const wrapper = montar([
      pediu('1', { kind: 'material_older', can_turn_on_private: false }),
    ]);

    expect(linhas(wrapper)[0].text()).toContain('o prazo de 7 dias');
    expect(ligar(wrapper)).toHaveLength(0);
  });

  it.each([
    ['private', true, ['true', 'true']],
    [null, true, ['true', 'false']],
    ['private', false, ['true', 'false']],
  ])(
    'os passos abertos com %s, privado liberado %s: comentário e privado marcados %s',
    (abrirEm, liberado, marcados) => {
      const wrapper = mount(CuidarDono, {
        props: {
          data: painelDoCuidado({
            care: 'on',
            modes: ['comment'],
            private_available: liberado,
          }),
          preview: vi.fn().mockResolvedValue(null),
          changing: true,
          abrirEm,
        },
        global: global('pt_BR'),
      });

      expect(
        wrapper.find('[data-ia-dono]').attributes('data-ia-dono-step')
      ).toBe('1');
      expect(
        wrapper
          .findAll('[data-ia-modo]')
          .map(opcao => opcao.attributes('aria-checked'))
      ).toEqual(marcados);
      expect(wrapper.find('[data-ia-dono-privado-marcado]').exists()).toBe(
        abrirEm === 'private' && liberado
      );
      wrapper.unmount();
    }
  );

  it.each([
    ['private', '', 1, 'Oi! Aqui está o e-book.'],
    ['private', 'A minha mensagem', 0, 'A minha mensagem'],
    [null, '', 0, ''],
  ])(
    'aberto com %s e a mensagem "%s", pede o começo escrito pela IA %s vez(es)',
    async (abrirEm, message, vezes, esperada) => {
      const draft = vi.fn().mockResolvedValue('Oi! Aqui está o e-book.');
      const wrapper = mount(CuidarDono, {
        props: {
          data: painelDoCuidado({
            care: 'on',
            modes: abrirEm ? ['comment'] : ['comment', 'private'],
            message,
          }),
          preview: vi.fn().mockResolvedValue(null),
          draft,
          changing: true,
          abrirEm,
        },
        global: global('pt_BR'),
      });
      await flushPromises();
      await wrapper.find('[data-ia-dono-next]').trigger('click');

      expect(draft).toHaveBeenCalledTimes(vezes);
      expect(wrapper.find('[data-ia-dono-message]').element.value).toBe(
        esperada
      );
      wrapper.unmount();
    }
  );
});
