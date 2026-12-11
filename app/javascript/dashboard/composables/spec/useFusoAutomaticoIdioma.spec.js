import { createApp, h, ref } from 'vue';
import { createI18n } from 'vue-i18n';
import { useFusoAutomatico } from '../useFusoAutomatico';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useStore } from 'dashboard/composables/store';
import {
  buildDashboardI18nMessages,
  marcarIdiomaDaContaAplicado,
  setDashboardLocale,
} from 'dashboard/i18n/localeLoader';

// #3664 — o catálogo em português só chega quando o teste mandar.
const catalogo = vi.hoisted(() => {
  let liberar;
  const chegou = new Promise(resolve => {
    liberar = resolve;
  });
  return { chegou, liberar };
});

vi.mock('dashboard/i18n/locale/pt_BR/index.js', async importOriginal => {
  await catalogo.chegou;
  return importOriginal();
});
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount');
vi.mock('dashboard/composables/useAdmin');
vi.mock('dashboard/composables/store');

const flush = () =>
  new Promise(resolve => {
    setTimeout(resolve);
  });

describe('useFusoAutomatico e o idioma da conta (#3664)', () => {
  let app;

  afterEach(() => {
    app?.unmount();
    vi.restoreAllMocks();
  });

  it('na carga direta, o aviso espera o idioma da conta e sai em português', async () => {
    // O painel nasce em inglês (idioma da página) e a conta é em português.
    const i18n = createI18n({
      legacy: false,
      ...(await buildDashboardI18nMessages('en')),
    });
    const dispatch = vi.fn().mockResolvedValue();
    useStore.mockReturnValue({ dispatch });
    useAccount.mockReturnValue({
      currentAccount: ref({ id: 1, custom_attributes: {}, settings: {} }),
      accountScopedRoute: name => ({ name }),
    });
    useAdmin.mockReturnValue({ isAdmin: ref(true) });
    vi.spyOn(Intl, 'DateTimeFormat').mockImplementation(() => ({
      resolvedOptions: () => ({ timeZone: 'America/Sao_Paulo' }),
    }));

    // Uma guarda de rota já trouxe a conta: o fuso grava antes de o App.vue
    // sequer começar a trocar o idioma.
    app = createApp({
      setup() {
        useFusoAutomatico();
        return () => h('div');
      },
    });
    app.use(i18n);
    app.mount(document.createElement('div'));
    await flush();
    expect(dispatch).toHaveBeenCalledWith('accounts/update', {
      timezone: 'America/Sao_Paulo',
      options: { silent: true },
    });
    expect(useAlert).not.toHaveBeenCalled();

    // Como no App.vue: a troca começa, o catálogo demora, nada de aviso em inglês.
    const troca = setDashboardLocale(i18n.global, 'pt_BR').finally(() =>
      marcarIdiomaDaContaAplicado(1)
    );
    await flush();
    expect(useAlert).not.toHaveBeenCalled();

    catalogo.liberar();
    await troca;
    await flush();

    expect(useAlert).toHaveBeenCalledWith(
      'Ajustamos o fuso da conta para o horário de São Paulo.',
      {
        type: 'link',
        to: { name: 'general_settings_index' },
        message: 'Trocar',
      }
    );
  });
});
