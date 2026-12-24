// #4084 — o Guia marcou os avisos como lidos: a lista aberta relê no lugar.
import { ref } from 'vue';
import { flushPromises, shallowMount } from '@vue/test-utils';
import { relerNasTelas } from 'dashboard/components/autonomia/guide/contaMudou';
import InboxList from './InboxList.vue';

const dispatch = vi.hoisted(() => vi.fn());
const VALORES = {
  'notifications/getMeta': {},
  'notifications/getUIFlags': {},
  'notifications/getFilteredNotificationsV4': () => [],
  'inboxes/getInboxById': () => ({}),
};
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
  useMapGetter: nome => ref(VALORES[nome]),
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: chave => chave }) }));
vi.mock('vue-router', () => ({
  useRoute: () => ({ name: 'inbox_view', params: {} }),
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({
    uiSettings: ref({ inbox_filter_by: { status: 'snoozed', type: 'read' } }),
  }),
}));
vi.mock('dashboard/components/autonomia/guide/useAvisosDoGuia', () => ({
  useAvisosDoGuia: () => ({ abrirNoAviso: vi.fn() }),
}));

it('relê a lista com os filtros da pessoa', async () => {
  shallowMount(InboxList, {
    global: { mocks: { $t: chave => chave }, stubs: { RouterView: true } },
  });
  await flushPromises();
  dispatch.mockClear();

  expect(relerNasTelas(['labels'])).toEqual(['labels']);
  expect(dispatch).not.toHaveBeenCalled();

  expect(relerNasTelas(['notifications/read_all'])).toEqual([]);
  expect(dispatch).toHaveBeenCalledWith(
    'notifications/index',
    expect.objectContaining({ page: 1, status: 'snoozed', type: 'read' })
  );
});
