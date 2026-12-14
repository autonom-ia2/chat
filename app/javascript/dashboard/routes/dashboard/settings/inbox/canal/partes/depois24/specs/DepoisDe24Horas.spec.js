import { mount, flushPromises } from '@vue/test-utils';
import WhatsappHybridAPI from 'dashboard/api/whatsappHybrid';
import DepoisDe24Horas from '../DepoisDe24Horas.vue';
import DesconectarCelular from '../DesconectarCelular.vue';

// #3669 — a parte "Depois de 24 horas": cada fase do celular leva a um passo, e nenhum fica sem saída.
vi.mock('dashboard/api/whatsappHybrid', () => ({
  default: {
    show: vi.fn(),
    connect: vi.fn(),
    reconnect: vi.fn(),
    requestCode: vi.fn(),
    updateSettings: vi.fn(),
    pause: vi.fn(),
    resume: vi.fn(),
    disconnect: vi.fn(),
  },
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', async () => {
  const { ref } = await import('vue');
  return { useAccount: () => ({ currentAccount: ref({ timezone: 'UTC' }) }) };
});
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: '1' }, query: {} }),
  useRouter: () => ({ push: vi.fn() }),
}));
vi.mock('qrcode', () => ({
  default: { toDataURL: vi.fn(async valor => `data:image/png;${valor}`) },
}));

const LIGADO = {
  available: true,
  status: 'WORKING',
  connected: true,
  same_number: true,
  phone: '+5511900000001',
  cloud_phone: '+5511900000001',
  risk_accepted: true,
  routing_enabled: true,
  disabled_origins: [],
  rate_limit_per_minute: 10,
  stats: { days: 7, by_origin: { manual: { sent: 4 } } },
};

// Recolhido com v-show: está no DOM (o aria-controls tem destino, e o que salvava continua montado), mas escondido.
const visivel = el =>
  el.exists() && !(el.attributes('style') || '').includes('display: none');

const montar = (dados, inbox = {}, provide = {}) => {
  WhatsappHybridAPI.show.mockResolvedValue({ data: dados });
  return mount(DepoisDe24Horas, {
    props: {
      inbox: { id: 9, phone_number: '+5511900000001', ...inbox },
    },
    global: {
      provide,
      stubs: {
        LigacoesDaCaixa: { template: '<div data-ligacoes-stub />' },
        PedirAjudaAEquipe: true,
        Dialog: true,
      },
    },
  });
};

describe('DepoisDe24Horas (#3669)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    WhatsappHybridAPI.updateSettings.mockImplementation(async (_, dados) => ({
      data: { ...LIGADO, ...dados },
    }));
  });

  it('ligado: na frente o estado e a chave; o que sai e o ritmo só abrem em Ajustar', async () => {
    const wrapper = montar(LIGADO);
    await flushPromises();
    expect(wrapper.find('[data-frente-titulo]').text()).toContain(
      'CANAL_24H.FRENTE.LIGADO_TITULO'
    );
    expect(visivel(wrapper.find('[data-d24-ajustes]'))).toBe(false);
    const ajustar = wrapper.find('[data-botao-ajustar]');
    expect(ajustar.attributes('aria-expanded')).toBe('false');
    expect(
      wrapper.find(`#${ajustar.attributes('aria-controls')}`).exists()
    ).toBe(true);
    await ajustar.trigger('click');
    expect(visivel(wrapper.find('[data-d24-ajustes]'))).toBe(true);
    expect(ajustar.attributes('aria-expanded')).toBe('true');
  });

  // #3831: ligado, mas sem nada marcado em Ajustar, a frente não diz que a resposta sai pelo celular.
  it('ligado e nada marcado: a frente e o resumo dizem que nada sai pelo celular', async () => {
    const wrapper = montar({
      ...LIGADO,
      disabled_origins: [
        'human',
        'bot',
        'automation',
        'crm_follow_up',
        'campaign',
      ],
    });
    await flushPromises();
    expect(wrapper.find('[data-celular-ligado]').text()).toContain(
      'CANAL_24H.FRENTE.LIGADO_NADA_MARCADO'
    );
    expect(wrapper.find('[data-celular-ligado]').text()).not.toContain(
      'CANAL_24H.FRENTE.LIGADO_TEXTO'
    );
    expect(wrapper.find('[data-frente-titulo]').text()).toContain(
      'CANAL_24H.FRENTE.LIGADO_NADA_TITULO'
    );
    expect(wrapper.text()).toContain('CANAL_24H.FRENTE.AJUSTAR_RESUMO_NADA');
  });

  it('quem só pode ver: o resumo do que está escolhido, sem botão de abrir nem ajustes travados', async () => {
    const wrapper = montar(LIGADO, {}, { canalSoPodeVer: true });
    await flushPromises();
    expect(wrapper.find('[data-resumo-ajustar]').exists()).toBe(true);
    expect(wrapper.find('[data-botao-ajustar]').exists()).toBe(false);
    // Os ajustes não abrem para ela; dali só fica o "Ver os últimos 7 dias" (#3791).
    expect(wrapper.find('[data-o-que-sai]').exists()).toBe(false);
    expect(wrapper.find('[data-ver-sete-dias]').exists()).toBe(true);
    // Desconectar não é dela: o cartão some, em vez de um botão travado.
    expect(wrapper.findComponent({ name: 'DesconectarCelular' }).exists()).toBe(
      false
    );
    // A chave da frente fica travada (cor sólida e a palavra), não apagada.
    expect(wrapper.find('[role="switch"]').attributes('aria-disabled')).toBe(
      'true'
    );
  });

  it('falta o aceite (tela 38): só o aviso e o desconectar, nada verde nem ajuste', async () => {
    const wrapper = montar(
      { ...LIGADO, risk_accepted: false },
      { whatsapp_hibrido: true }
    );
    await flushPromises();
    expect(wrapper.find('[data-celular-ligado]').exists()).toBe(false);
    expect(wrapper.find('[data-ligacoes-stub]').exists()).toBe(false);
    expect(wrapper.find('[data-o-que-sai]').exists()).toBe(false);
    expect(wrapper.find('[data-desconectar]').exists()).toBe(true);
  });

  it('sem celular: pede o aceite antes de conectar e grava o aceite logo depois', async () => {
    const wrapper = montar({ available: true, status: 'not_connected' });
    await flushPromises();
    WhatsappHybridAPI.connect.mockResolvedValue({
      data: { available: true, status: 'SCAN_QR_CODE', qr: 'abc' },
    });

    await wrapper.find('[data-botao-conectar]').trigger('click');
    await flushPromises();
    expect(WhatsappHybridAPI.connect).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('CANAL_24H.CONECTAR.FALTA_ACEITE');

    await wrapper.find('[data-aceite] input').setValue(true);
    await wrapper.find('[data-botao-conectar]').trigger('click');
    await flushPromises();
    expect(WhatsappHybridAPI.connect).toHaveBeenCalledWith(9);
    expect(WhatsappHybridAPI.updateSettings).toHaveBeenCalledWith(9, {
      risk_accepted: true,
    });
  });

  it('conectado: a chave desliga o envio pelo celular sem desconectar', async () => {
    const wrapper = montar(LIGADO);
    await flushPromises();
    expect(wrapper.find('[data-celular-ligado]').exists()).toBe(true);

    await wrapper.find('[data-chave-24h]').trigger('click');
    await flushPromises();
    expect(WhatsappHybridAPI.updateSettings).toHaveBeenCalledWith(9, {
      routing_enabled: false,
    });
    expect(WhatsappHybridAPI.disconnect).not.toHaveBeenCalled();
    expect(WhatsappHybridAPI.pause).not.toHaveBeenCalled();
  });

  it('o celular caiu: diz o que houve e leva a conectar de novo', async () => {
    const wrapper = montar({
      ...LIGADO,
      connected: false,
      status: 'failed',
    });
    await flushPromises();
    expect(wrapper.find('[data-caiu]').exists()).toBe(true);
    WhatsappHybridAPI.reconnect.mockResolvedValue({});
    await wrapper.find('[data-conectar-de-novo]').trigger('click');
    await flushPromises();
    expect(WhatsappHybridAPI.reconnect).toHaveBeenCalledWith(9);
  });

  it('celular de outro número: tira sozinho uma vez e mostra o QR Code do certo', async () => {
    WhatsappHybridAPI.reconnect.mockResolvedValue({});
    montar({ ...LIGADO, same_number: false, phone: '+5511900000002' });
    await flushPromises();
    expect(WhatsappHybridAPI.reconnect).toHaveBeenCalledTimes(1);
  });

  it('o servidor do WhatsApp sem resposta: avisa que tenta sozinho e dá "Tentar agora"', async () => {
    WhatsappHybridAPI.show.mockRejectedValue({ response: { status: 503 } });
    const wrapper = mount(DepoisDe24Horas, {
      props: { inbox: { id: 9 } },
      global: { stubs: { PedirAjudaAEquipe: true, LigacoesDaCaixa: true } },
    });
    await flushPromises();
    expect(wrapper.find('[data-fora-do-ar]').exists()).toBe(true);
    expect(wrapper.find('[data-tentar-agora]').exists()).toBe(true);
  });

  it.each([
    [{ whatsapp_hibrido: true }, true],
    [{ waha_ligacoes_na_conta: true }, false],
    [{}, false],
  ])('"Atender ligações" (%j) aparece: %s', async (inbox, aparece) => {
    const wrapper = montar(LIGADO, inbox);
    await flushPromises();
    expect(wrapper.find('[data-ligacoes-stub]').exists()).toBe(aparece);
  });
});

// #3897 — na janela de desconectar, primeiro o que se perde (círculo com menos), a garantia por último (círculo com ok).
describe('DesconectarCelular (#3897)', () => {
  const itens = comLigacoes =>
    mount(DesconectarCelular, {
      props: { comLigacoes },
      global: { stubs: { Dialog: { template: '<div><slot /></div>' } } },
    }).findAll('[data-item]');

  it.each([
    [false, ['ITEM_1', 'ITEM_4', 'ITEM_3']],
    [true, ['ITEM_1', 'ITEM_LIGACOES', 'ITEM_4', 'ITEM_3']],
  ])(
    'com ligações = %s: perdas primeiro, garantia por último',
    (com, ordem) => {
      const lista = itens(com);
      expect(lista.map(li => li.attributes('data-item'))).toEqual(ordem);
      lista.forEach(li => {
        const icone = li.find('[aria-hidden="true"]').classes();
        const garantia = li.attributes('data-item') === 'ITEM_3';
        expect(icone).toContain(
          garantia ? 'i-lucide-circle-check' : 'i-lucide-circle-minus'
        );
        expect(icone).toContain(garantia ? 'text-n-teal-11' : 'text-n-ruby-11');
        // Quem usa leitor de tela ouve a mesma separação que o ícone mostra.
        expect(li.find('.sr-only').text()).toBe(
          `CANAL_24H.DESCONECTAR.${garantia ? 'SR_GARANTIA' : 'SR_PERDA'}`
        );
      });
    }
  );
});
