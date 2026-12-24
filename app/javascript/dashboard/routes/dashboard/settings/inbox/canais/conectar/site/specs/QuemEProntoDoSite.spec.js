import { mount, flushPromises } from '@vue/test-utils';
import QuemAtende from '../../QuemAtende.vue';
import CanalPronto from '../../CanalPronto.vue';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import { guardarVolta } from 'dashboard/routes/dashboard/autonomia/agentes/utils/voltaAoAgente';
import { EU, criarLoja, destino, global } from '../../specs/apoio';

// #3910 — Quem atende e Pronto do chat do site: o site no ar vira uma linha; o que falta colar, o aviso, com o passo 1
// marcado no trilho. O Pronto tem três jeitos (no site, mandou o código, nada mandado) e não pede de novo o que já foi feito.

vi.mock('vue-i18n', async () => {
  const { traduzir: t } = await import('../../specs/apoio');
  return { useI18n: () => ({ t, locale: { value: 'pt_BR' } }) };
});
const { rota } = vi.hoisted(() => ({
  rota: { name: '', params: { accountId: '7', inbox_id: '51' }, query: {} },
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));
vi.mock('dashboard/api/inboxMembers', () => ({
  default: { show: vi.fn(), update: vi.fn() },
}));

const SITE = {
  id: 51,
  name: 'Loja',
  channel_type: 'Channel::WebWidget',
  website_url: 'https://lojaexemplo.com.br',
  web_widget_script: '<script>chat()</script>',
};
const VISTO = {
  ...SITE,
  site_last_seen_at: Math.floor(Date.now() / 1000),
  site_last_seen_origin: 'https://www.lojaexemplo.com.br',
};
const estado = { flagSite: true, caixas: [SITE], equipe: [EU] };
let montadas = [];
const montar = async componente => {
  const wrapper = mount(componente, {
    attachTo: document.body,
    global: global(
      criarLoja(estado, { 'inboxes/atualizarSinalDoSite': () => {} }),
      { Avatar: true }
    ),
  });
  montadas.push(wrapper);
  await flushPromises();
  return wrapper;
};
const trilhoFalta = wrapper =>
  wrapper.findAll('[data-passo]').map(passo => passo.attributes('data-passo'));

beforeEach(() => {
  estado.caixas = [SITE];
  rota.query = {};
  window.open = vi.fn();
  InboxMembersAPI.show.mockReset().mockResolvedValue({
    data: { payload: [EU] },
  });
});
afterEach(() => {
  montadas.forEach(wrapper => wrapper.unmount());
  montadas = [];
});

describe('Quem atende do site', () => {
  beforeEach(() => {
    rota.name = 'settings_inboxes_quem_atende';
  });

  it('com o chat no site, uma linha confirma e o título fala do site', async () => {
    estado.caixas = [VISTO];
    const wrapper = await montar(QuemAtende);
    expect(wrapper.find('[data-conexao="no-site"]').text()).toContain(
      'Chat no site'
    );
    expect(wrapper.find('[data-conexao="no-site"]').text()).toContain(
      'lojaexemplo.com.br'
    );
    expect(wrapper.find('h1').text()).toBe(
      'Por enquanto, você atende pelo chat do site'
    );
    expect(wrapper.text()).not.toContain('QR');
  });

  it('sem o chat no site, o aviso diz que pode seguir', async () => {
    const wrapper = await montar(QuemAtende);
    expect(wrapper.find('[data-conexao="falta-site"]').text()).toContain(
      'O chat ainda não apareceu no site'
    );
    expect(trilhoFalta(wrapper)).toContain('falta');
  });

  it('a pessoa disse que vê o botão: a linha, sem afirmar onde foi visto', async () => {
    rota.query = { site: 'visto' };
    const wrapper = await montar(QuemAtende);
    expect(wrapper.find('[data-conexao="no-site"]').text()).toBe(
      'Chat no site'
    );
  });
});

describe('Pronto do site', () => {
  beforeEach(() => {
    rota.name = 'settings_inboxes_pronto';
  });

  it('no site: "Ver as conversas" e o teste em "Se quiser"', async () => {
    estado.caixas = [VISTO];
    const wrapper = await montar(CanalPronto);
    const pronto = wrapper.find('[data-pronto-do-site]');
    expect(pronto.attributes('data-jeito')).toBe('NO_SITE');
    expect(wrapper.find('h1').text()).toBe('Pronto! O chat está no seu site');
    expect(destino(wrapper.find('[data-ver-conversas]'))).toEqual({
      name: 'inbox_dashboard',
      params: { accountId: '7', inbox_id: 51 },
    });
    expect(wrapper.find('[data-testar]').attributes('href')).toBe(
      'https://lojaexemplo.com.br'
    );
  });

  it('mandou pelo WhatsApp: não pede de novo, deixa "Mandar de novo"', async () => {
    rota.query = { site: 'whatsapp' };
    const wrapper = await montar(CanalPronto);
    expect(wrapper.find('[data-pronto-do-site]').attributes('data-jeito')).toBe(
      'MANDOU'
    );
    expect(wrapper.find('[data-falta-o-codigo]').exists()).toBe(false);
    await wrapper.find('[data-mandar-de-novo]').trigger('click');
    expect(window.open.mock.calls[0][0]).toContain('https://wa.me/?text=');
  });

  it('quem veio do agente só volta a ele depois que o código foi mandado', async () => {
    guardarVolta({ conta: 7, passo: 'conectar', id: 5, nome: 'Clara' });
    const wrapper = await montar(CanalPronto);
    expect(wrapper.find('[data-voltar-ao-agente]').exists()).toBe(false);
    await wrapper.find('[data-mandar-o-codigo]').trigger('click');
    expect(destino(wrapper.get('[data-voltar-ao-agente]')).query).toEqual({
      opcao: 'seguro',
      conectou: 51,
    });
    window.sessionStorage.clear();
  });

  it('nada mandado: o aviso com o botão que resolve e "Eu mesmo coloco"', async () => {
    const wrapper = await montar(CanalPronto);
    expect(wrapper.find('h1').text()).toBe(
      'Quase lá: falta o código chegar ao site'
    );
    expect(destino(wrapper.find('[data-eu-mesmo]'))).toEqual({
      name: 'settings_inboxes_conectar',
      params: { accountId: '7', inbox_id: '51' },
      query: { modo: 'eu' },
    });
    await wrapper.find('[data-mandar-o-codigo]').trigger('click');
    expect(window.open).toHaveBeenCalled();
    expect(wrapper.find('[data-pronto-do-site]').attributes('data-jeito')).toBe(
      'MANDOU'
    );
  });
});
