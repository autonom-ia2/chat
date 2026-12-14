import { mount, flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import InboxesAPI from 'dashboard/api/inboxes';
import LigacoesDaMeta from '../LigacoesDaMeta.vue';

// #3774: quem usa o painel conhece "WhatsApp", não "Meta". Nos quatro estados (precisa liberar, pedindo, recusou e
// confirmar desligar) nenhuma frase fala da Meta; o nome do lugar aparece uma vez, no rótulo à parte da recusa.
withFullI18n('pt_BR');

vi.mock('vuex', () => ({
  useStore: () => ({ dispatch: vi.fn(() => Promise.resolve()) }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/inboxes', () => ({
  default: {
    enableWhatsappCalling: vi.fn(),
    disableWhatsappCalling: vi.fn(),
    show: vi.fn(() => new Promise(() => {})),
  },
}));

const montar = (providerConfig = {}) =>
  mount(LigacoesDaMeta, {
    props: { inbox: { id: 5, provider_config: providerConfig } },
    global: { stubs: { PedirAjudaAEquipe: true, TextArea: true } },
  });
const vezesMeta = texto => texto.split('Meta').length - 1;

describe('LigacoesDaMeta: frases sem "Meta" (#3774)', () => {
  beforeEach(() => vi.clearAllMocks());

  it('precisa liberar', () => {
    const wrapper = montar();
    expect(wrapper.find('[data-frente-apoio]').text()).toBe(
      'Ao ligar, pedimos a liberação ao WhatsApp. Leva alguns segundos.'
    );
    expect(vezesMeta(wrapper.text())).toBe(0);
  });

  it('precisa liberar, para quem só vê: o aviso sem "Meta"', () => {
    const wrapper = mount(LigacoesDaMeta, {
      props: { inbox: { id: 5, provider_config: {} } },
      global: {
        provide: { canalSoPodeVer: true, canalQuemMuda: 'Bruno Lima' },
        stubs: { PedirAjudaAEquipe: true },
      },
    });
    const aviso = wrapper.find('[data-meta-info]');
    expect(aviso.text()).toContain('WhatsApp');
    expect(vezesMeta(aviso.text())).toBe(0);
  });

  it('pedindo', async () => {
    InboxesAPI.enableWhatsappCalling.mockReturnValue(new Promise(() => {}));
    const wrapper = montar();
    await wrapper.find('[data-chave-meta]').trigger('click');
    await flushPromises();
    const aviso = wrapper.find('[data-meta-pedindo]');
    expect(aviso.text()).toContain('WhatsApp');
    expect(vezesMeta(aviso.text())).toBe(0);
    expect(wrapper.find('[data-chave-esperando]').exists()).toBe(true);
  });

  it('recusou: a frase fala do WhatsApp; a Meta só no rótulo à parte, uma vez', async () => {
    InboxesAPI.enableWhatsappCalling.mockRejectedValue({
      response: { status: 422 },
    });
    const wrapper = montar();
    await wrapper.find('[data-chave-meta]').trigger('click');
    await flushPromises();
    const aviso = wrapper.find('[data-meta-recusou]');
    // a frase não fala da Meta; o lugar e o que fazer são anunciados junto com ela
    const alerta = aviso.find('[role="alert"]');
    expect(vezesMeta(alerta.find('p:nth-of-type(2)').text())).toBe(0);
    expect(alerta.find('[data-meta-recusou-onde]').exists()).toBe(true);
    expect(alerta.find('[data-meta-recusou-o-que-fazer]').exists()).toBe(true);
    expect(vezesMeta(aviso.text())).toBe(1);
    expect(aviso.find('[data-meta-recusou-onde]').text()).toContain('Meta');
    // a ordem: a frase, o lugar e o que fazer
    const partes = aviso.findAll('p').map(p => p.attributes());
    const onde = partes.findIndex(a => 'data-meta-recusou-onde' in a);
    const fazer = partes.findIndex(a => 'data-meta-recusou-o-que-fazer' in a);
    expect(onde).toBeGreaterThan(0);
    expect(fazer).toBe(onde + 1);
    expect(aviso.find('[data-meta-recusou-o-que-fazer]').text()).toBe(
      'Já liberou lá? Toque em Pedir de novo. Não sabe como? A nossa equipe faz com você.'
    );
  });

  it('#3761: a resposta guardada (esperando, recusa com o motivo, falha nossa) sem "Meta" nas frases', () => {
    const comPedido = pedido =>
      mount(LigacoesDaMeta, {
        props: {
          inbox: { id: 5, provider_config: {}, calling_request: pedido },
        },
        global: { stubs: { PedirAjudaAEquipe: true, TextArea: true } },
      });
    const daqui = minutos =>
      new Date(Date.now() + minutos * 60000).toISOString();
    const esperando = comPedido({
      status: 'refused',
      at: daqui(0),
      retry_at: daqui(5),
    }).find('[data-meta-esperando]');
    expect(esperando.text()).toContain('Vamos pedir de novo sozinhos às');
    expect(esperando.text()).not.toContain('{hora}');
    expect(vezesMeta(esperando.text())).toBe(0);

    const recusa = comPedido({
      status: 'refused',
      reason: 'Número sem permissão para ligações.',
      at: '2026-12-13T14:05:00Z',
    }).find('[data-meta-recusou]');
    expect(recusa.find('[data-meta-recusou-motivo]').text()).toContain(
      'O que o WhatsApp respondeu em'
    );
    expect(vezesMeta(recusa.text())).toBe(1);

    const falhou = comPedido({ status: 'failed', at: daqui(0) }).find(
      '[data-meta-falhou]'
    );
    expect(falhou.text()).toContain('Pedir de novo');
    expect(vezesMeta(falhou.text())).toBe(0);
  });

  it('confirmar desligar', async () => {
    const wrapper = montar({ calling_enabled: true });
    await wrapper.find('[data-chave-meta]').trigger('click');
    const aviso = wrapper.find('[data-meta-confirmar-desligar]');
    expect(aviso.text()).toContain('WhatsApp');
    expect(vezesMeta(aviso.text())).toBe(0);
    expect(wrapper.find('[data-so-pausar-meta]').text()).toBe(
      'Pausar por enquanto'
    );
  });
});
