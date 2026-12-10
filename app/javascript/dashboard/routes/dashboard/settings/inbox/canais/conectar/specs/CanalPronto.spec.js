import { mount, flushPromises } from '@vue/test-utils';
import CanalPronto from '../CanalPronto.vue';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import { ehRotaDaJornada } from '../jornada';
import { CANAL, EU, criarLoja, destino, global } from './apoio';

// #3651 — Pronto: o que ficou ligado e um botão principal. Sem o QR Code lido, a tela diz o passo que falta.

vi.mock('vue-i18n', async () => {
  const { traduzir } = await import('./apoio');
  return { useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }) };
});

const { rota } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_pronto',
    params: { accountId: '7', inbox_id: '42' },
    query: {},
  },
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));
vi.mock('dashboard/api/inboxMembers', () => ({
  default: { show: vi.fn() },
}));

const estado = { flag: true };
const montar = async () => {
  const wrapper = mount(CanalPronto, { global: global(criarLoja(estado)) });
  await flushPromises();
  return wrapper;
};

describe('CanalPronto', () => {
  beforeEach(() => {
    estado.caixas = [{ ...CANAL }];
    InboxMembersAPI.show.mockReset();
    InboxMembersAPI.show.mockResolvedValue({
      data: { payload: [{ id: 2, name: 'Bruno Lima' }, EU] },
    });
  });

  it('conectado: os três passos feitos, o resumo e "Ver as conversas" como botão principal', async () => {
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe(
      'Pronto. Seu WhatsApp já atende por aqui'
    );
    expect(wrapper.findAll('[data-passo="feito"]')).toHaveLength(3);
    expect(wrapper.find('[data-passo-no-celular]').text()).toBe(
      'Os 3 passos estão feitos'
    );
    const resumo = wrapper.find('[data-resumo]').text();
    expect(resumo).toContain('Vendas');
    expect(resumo).toContain('+55 11 90000-0001');
    expect(resumo).toContain('Você e Bruno Lima');
    expect(destino(wrapper.find('[data-ver-conversas]'))).toEqual({
      name: 'inbox_dashboard',
      params: { accountId: 7, inbox_id: 42 },
    });
    expect(destino(wrapper.find('[data-outro-canal]')).name).toBe(
      'settings_inbox_new'
    );
    expect(destino(wrapper.find('[data-proximo="ANTIGAS"]')).params.tab).toBe(
      'connection'
    );
    expect(wrapper.text()).not.toContain('aixa de entrada');
  });

  it('sem o QR Code lido: a última etapa não ganha o ✓ e o botão principal volta ao QR Code', async () => {
    estado.caixas = [{ ...CANAL, waha_nunca_conectada: true }];
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe('Quase lá. Falta ler o QR Code');
    expect(wrapper.findAll('[data-passo="feito"]')).toHaveLength(2);
    expect(wrapper.find('[data-falta-o-qr]').text()).toContain(
      'toque em Conectar no canal Vendas'
    );
    expect(destino(wrapper.find('[data-ler-agora]')).name).toBe(
      'settings_inboxes_conectar'
    );
    expect(destino(wrapper.find('[data-ir-para-canais]')).name).toBe(
      'settings_inbox_list'
    );
    expect(wrapper.find('[data-ver-conversas]').exists()).toBe(false);
    expect(wrapper.find('[data-proximos]').exists()).toBe(false);
  });

  it('número bloqueado ou conexão em conserto: não manda ler o QR Code, leva à conexão do canal', async () => {
    estado.caixas = [
      { ...CANAL, waha_desconectada: true, waha_motivo: 'engine_issue' },
    ];
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe(
      'Quase lá. Falta o WhatsApp conectar'
    );
    expect(wrapper.find('[data-falta-o-qr]').exists()).toBe(false);
    expect(wrapper.find('[data-conexao-parada]').text()).toContain(
      'Abra a conexão do canal Vendas para ver o que falta'
    );
    const ver = wrapper.find('[data-ler-agora]');
    expect(ver.text()).toBe('Ver o que falta');
    expect(destino(ver).name).toBe('settings_inboxes_conectar');
  });

  it('se a equipe do canal não carregar, o resumo segue sem a linha de quem atende', async () => {
    InboxMembersAPI.show.mockRejectedValue(new Error('rede'));
    const wrapper = await montar();
    expect(wrapper.find('[data-quem]').exists()).toBe(false);
    expect(wrapper.find('[data-resumo]').text()).toContain('Vendas');
  });
});

describe('ehRotaDaJornada', () => {
  it('só as telas da jornada do WhatsApp do celular ficam sem o trilho antigo', () => {
    const rotaDe = (name, params = {}) => ({ name, params });
    expect(ehRotaDaJornada(rotaDe('settings_inboxes_conectar'))).toBe(true);
    expect(ehRotaDaJornada(rotaDe('settings_inboxes_quem_atende'))).toBe(true);
    expect(ehRotaDaJornada(rotaDe('settings_inboxes_pronto'))).toBe(true);
    expect(
      ehRotaDaJornada(
        rotaDe('settings_inboxes_page_channel', { sub_page: 'whatsapp_api' })
      )
    ).toBe(true);
    expect(
      ehRotaDaJornada(
        rotaDe('settings_inboxes_page_channel', { sub_page: 'whatsapp' })
      )
    ).toBe(false);
    expect(ehRotaDaJornada(rotaDe('settings_inboxes_add_agents'))).toBe(false);
  });
});
