import { flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import en from 'dashboard/i18n/locale/en/metaAdsComentariosIa.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import CuidarDono from '../CuidarDono.vue';
import { painelDoCuidado } from './painelDoCuidado';

// #4039: "Ligar o envio" abre os passos com o privado já marcado e o começo da mensagem escrito.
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

const global = locale => ({
  plugins: [
    createI18n({ legacy: false, locale, messages: { pt_BR: ptBR, en } }),
  ],
  stubs: { 'router-link': { template: '<a><slot /></a>' } },
});
describe('CuidarDono: aberto para ligar o envio no privado (#4039)', () => {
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
