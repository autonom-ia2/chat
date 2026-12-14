import { mount, flushPromises } from '@vue/test-utils';
import QuemAtende from '../../QuemAtende.vue';
import CanalPronto from '../../CanalPronto.vue';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import { EU, criarLoja, destino, global, traduzir } from '../../specs/apoio';

// #3793 PR 5 — Quem atende e Pronto falam do e-mail: sem QR Code, número nem cadastro da Meta.

vi.mock('vue-i18n', async () => {
  const { traduzir: t } = await import('../../specs/apoio');
  return { useI18n: () => ({ t, locale: { value: 'pt_BR' } }) };
});
const { rota } = vi.hoisted(() => ({
  rota: { name: '', params: { accountId: '7', inbox_id: '60' }, query: {} },
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));
vi.mock('dashboard/api/inboxMembers', () => ({
  default: { show: vi.fn(), update: vi.fn() },
}));

const DO_EMAIL = {
  id: 60,
  name: 'Contato',
  channel_type: 'Channel::Email',
  email: 'contato@loja.com.br',
};
const estado = { flagEmail: true, caixas: [DO_EMAIL], equipe: [EU] };
const montar = async componente => {
  const wrapper = mount(componente, {
    global: global(criarLoja(estado), { Avatar: true }),
  });
  await flushPromises();
  return wrapper;
};

beforeEach(() => {
  InboxMembersAPI.show.mockReset();
});

it('Quem atende: o e-mail conectou, e o título fala do e-mail', async () => {
  rota.name = 'settings_inboxes_quem_atende';
  InboxMembersAPI.show.mockResolvedValue({ data: { payload: [] } });
  const wrapper = await montar(QuemAtende);
  expect(wrapper.text()).toContain(
    traduzir('CONECTAR_EMAIL.QUEM.CONECTOU.TITULO')
  );
  expect(wrapper.find('h1').text()).toBe(
    traduzir('CONECTAR_EMAIL.QUEM.TITULO_SO_EU')
  );
  expect(wrapper.text()).not.toContain('QR');
});

it('Pronto: o resumo traz o e-mail, e o principal é ver as conversas', async () => {
  rota.name = 'settings_inboxes_pronto';
  InboxMembersAPI.show.mockResolvedValue({ data: { payload: [EU] } });
  const wrapper = await montar(CanalPronto);
  expect(wrapper.find('[data-pronto-do-email]').exists()).toBe(true);
  expect(wrapper.find('h1').text()).toBe(
    traduzir('CONECTAR_EMAIL.PRONTO.TITULO')
  );
  expect(wrapper.find('[data-resumo]').text()).toContain('contato@loja.com.br');
  expect(wrapper.find('[data-teste]').text()).toContain('contato@loja.com.br');
  expect(destino(wrapper.find('[data-ver-conversas]'))).toEqual({
    name: 'inbox_dashboard',
    params: { accountId: '7', inbox_id: 60 },
  });
});

it('Pronto sem ninguém marcado: leva de volta a Quem atende', async () => {
  rota.name = 'settings_inboxes_pronto';
  InboxMembersAPI.show.mockResolvedValue({ data: { payload: [] } });
  const wrapper = await montar(CanalPronto);
  expect(wrapper.find('[data-sem-equipe]').exists()).toBe(true);
  expect(destino(wrapper.find('[data-escolher-quem-atende]')).name).toBe(
    'settings_inboxes_quem_atende'
  );
});
