// #3791 — "Depois de 24 horas" fora do fieldset travado da página: quem só vê o canal lê cada fase do celular sem nenhum
// controle que mude (nem pelo teclado), lê a quem pedir pelo nome, e continua com Tentar agora, Pedir ajuda e Ver os
// últimos 7 dias.
import { mount, flushPromises, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import WhatsappHybridAPI from 'dashboard/api/whatsappHybrid';
import DepoisDe24Horas from '../DepoisDe24Horas.vue';

withFullI18n('pt_BR');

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

const PEDIDO = { nome: 'Bruno', endereco: 'mailto:bruno@exemplo.com' };
const montar = (
  dados,
  { soVer = true, quem = 'Bruno Lima', pedido = PEDIDO, somar } = {}
) => {
  if (dados instanceof Error) WhatsappHybridAPI.show.mockRejectedValue(dados);
  else WhatsappHybridAPI.show.mockResolvedValue({ data: dados });
  return mount(DepoisDe24Horas, {
    props: { inbox: { id: 9, phone_number: '+5511900000001' } },
    global: {
      provide: {
        canalSoPodeVer: soVer,
        canalQuemMuda: quem,
        canalPedidoAoAdmin: pedido,
        ...(somar ? { canalPecaNaParte: somar } : {}),
      },
      stubs: {
        RouterLink: RouterLinkStub,
        LigacoesDaCaixa: { template: '<div data-ligacoes-stub />' },
        PedirAjudaAEquipe: { template: '<a data-pedir-ajuda href="#" />' },
        Dialog: true,
      },
    },
  });
};

// Nada que mude: todo botão que sobra é um dos que só leem (ou a chave travada) e não há campo nenhum.
const SO_LEEM = [
  'data-ver-sete-dias',
  'data-tentar-agora',
  'data-ver-como-sai',
];
const semNadaQueMude = wrapper => {
  expect(wrapper.findAll('input, textarea, select').length).toBe(0);
  wrapper.findAll('button').forEach(botao => {
    const atributos = botao.attributes();
    const soLe =
      atributos['aria-disabled'] === 'true' ||
      'aria-expanded' in atributos ||
      SO_LEEM.some(marca => marca in atributos);
    expect(soLe, botao.html()).toBe(true);
  });
};
const nadaMudou = () => {
  [
    'connect',
    'reconnect',
    'requestCode',
    'updateSettings',
    'pause',
    'resume',
    'disconnect',
  ].forEach(acao => expect(WhatsappHybridAPI[acao]).not.toHaveBeenCalled());
};

describe('DepoisDe24Horas: quem só vê (#3791)', () => {
  beforeEach(() => vi.clearAllMocks());

  it('ligado: lê o estado e o resumo e abre os últimos 7 dias', async () => {
    const wrapper = montar(LIGADO);
    await flushPromises();
    semNadaQueMude(wrapper);
    expect(wrapper.find('[data-chave-24h]').attributes('aria-disabled')).toBe(
      'true'
    );
    await wrapper.find('[data-chave-24h]').trigger('click');
    await wrapper.find('[data-ver-sete-dias]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-ver-sete-dias]').exists()).toBe(false);
    expect(wrapper.text()).toContain('O que saiu pelo celular conectado.');
    nadaMudou();
  });

  it('sem celular: não marca o aceite nem conecta, e sabe a quem pedir', async () => {
    const wrapper = montar({ available: true, status: 'not_connected' });
    await flushPromises();
    expect(wrapper.find('[data-botao-conectar]').exists()).toBe(false);
    expect(wrapper.find('[data-aceite]').exists()).toBe(false);
    expect(wrapper.find('[data-peca-a-quem-muda]').text()).toBe(
      'Para conectar o celular, peça a Bruno Lima.'
    );
    // #3763: "Esse número não está no WhatsApp Business?" é de quem conecta.
    expect(wrapper.find('[data-sem-business]').exists()).toBe(false);
    semNadaQueMude(wrapper);
  });

  it('sem a lista da equipe, pede a quem cuida da conta, nunca a um nome vazio', async () => {
    const wrapper = montar(
      { available: true, status: 'not_connected' },
      { quem: '' }
    );
    await flushPromises();
    expect(wrapper.find('[data-peca-a-quem-muda]').text()).toBe(
      'Para conectar o celular, peça a quem cuida da conta na sua empresa.'
    );
  });

  it('o celular caiu: sem "Conectar de novo", com a quem pedir', async () => {
    const wrapper = montar({ ...LIGADO, connected: false, status: 'failed' });
    await flushPromises();
    expect(wrapper.find('[data-caiu]').exists()).toBe(true);
    expect(wrapper.find('[data-conectar-de-novo]').exists()).toBe(false);
    // #3763: sem "Leva 1 minuto": quem lê não é quem conecta.
    expect(wrapper.find('[data-peca-a-quem-muda]').text()).toBe(
      'Para conectar de novo, peça a Bruno Lima.'
    );
    semNadaQueMude(wrapper);
    nadaMudou();
  });

  it('celular de outro número: a tela não tira o celular por ela e diz a quem pedir', async () => {
    const wrapper = montar({
      ...LIGADO,
      same_number: false,
      phone: '+5511900000002',
    });
    await flushPromises();
    expect(wrapper.find('[data-celular-certo]').exists()).toBe(false);
    // #3763: o pedido com o caminho logo abaixo, como nos outros estados.
    expect(wrapper.find('[data-peca-a-quem-muda]').text()).toBe(
      'Para ler o QR Code com o celular certo, peça a Bruno Lima.'
    );
    expect(
      wrapper.find('[data-outro-numero] [data-peca-escrever]').exists()
    ).toBe(true);
    semNadaQueMude(wrapper);
    nadaMudou();
  });

  it('conectando: sem QR Code nem código, e a tela não pede um novo por ela', async () => {
    const wrapper = montar({
      available: true,
      status: 'SCAN_QR_CODE',
      qr: 'abc',
    });
    await flushPromises();
    expect(wrapper.find('[data-conectando-so-ver]').exists()).toBe(true);
    expect(wrapper.find('img').exists()).toBe(false);
    expect(wrapper.findComponent({ name: 'QrDoCelular' }).exists()).toBe(false);
    semNadaQueMude(wrapper);
    nadaMudou();
  });

  it('preparando: sem "Desistir por agora"', async () => {
    const wrapper = montar({ available: true, status: 'x', preparing: true });
    await flushPromises();
    expect(wrapper.find('[data-preparando]').exists()).toBe(true);
    expect(wrapper.find('[data-desistir]').exists()).toBe(false);
    semNadaQueMude(wrapper);
  });

  it('falta o aceite: sem a caixa de marcar nem "Começar a responder"', async () => {
    const wrapper = montar({ ...LIGADO, risk_accepted: false });
    await flushPromises();
    expect(wrapper.find('[data-falta-aceite-card]').text()).toContain(
      'Para começar, peça a Bruno Lima para confirmar e ligar a resposta pelo celular.'
    );
    expect(wrapper.find('[data-comecar]').exists()).toBe(false);
    semNadaQueMude(wrapper);
  });

  it('a frase com cadeado traz o caminho: o e-mail pronto a quem cuida da conta', async () => {
    const wrapper = montar({ available: true, status: 'not_connected' });
    await flushPromises();
    expect(wrapper.find('[data-conectar]').text()).toContain(
      'O celular deste número ainda não está conectado'
    );
    const escrever = wrapper.find('[data-peca-escrever]');
    expect(escrever.attributes('href')).toBe('mailto:bruno@exemplo.com');
    expect(escrever.text()).toContain('Bruno');
  });

  it('sem administrador com e-mail, o caminho é pedir ajuda à equipe', async () => {
    const wrapper = montar(
      { available: true, status: 'not_connected' },
      { quem: '', pedido: null }
    );
    await flushPromises();
    expect(wrapper.find('[data-peca-escrever]').exists()).toBe(false);
    expect(
      wrapper.find('[data-peca-pedir-ajuda] [data-pedir-ajuda]').exists()
    ).toBe(true);
  });

  it('QR Code vencido sem ser lido: não diz que está sendo conectado, diz a quem pedir', async () => {
    const wrapper = montar({ available: true, status: 'failed' });
    await flushPromises();
    expect(wrapper.find('[data-conectando-so-ver]').exists()).toBe(false);
    expect(wrapper.find('[data-qr-venceu-so-ver]').text()).toContain(
      'O QR Code venceu sem ser lido. Para conectar, peça a Bruno Lima.'
    );
    semNadaQueMude(wrapper);
    nadaMudou();
  });

  it('desligado e pausado: a frase diz a quem pedir, nunca "ative a chave"', async () => {
    const desligado = montar({ ...LIGADO, routing_enabled: false });
    await flushPromises();
    expect(desligado.find('[data-frente-texto]').text()).toBe(
      'O celular continua conectado. Para voltar a responder por ele, peça a Bruno Lima: não precisa ler QR Code.'
    );
    const pausado = montar({ ...LIGADO, paused: true });
    await flushPromises();
    expect(pausado.find('[data-frente-texto]').text()).toContain(
      'Para voltar, peça a Bruno Lima'
    );
    expect(pausado.text()).not.toContain('ative a chave');
    expect(pausado.find('[data-chave-24h] [data-estado-da-chave]').text()).toBe(
      'Pausado'
    );
    semNadaQueMude(pausado);
  });

  // #3762: abrir o outro canal só lê, então fica; apagar ela pede, com o e-mail pronto quando há administrador.
  it('o mesmo número em outro canal: pede para apagar, e o link que só abre o outro canal', async () => {
    const wrapper = montar({
      ...LIGADO,
      same_number_inboxes: [{ id: 12, nome: 'WhatsApp Loja Sul' }],
    });
    await flushPromises();
    const aviso = wrapper.find('[data-aviso-mesmo-numero]');
    expect(aviso.text()).toContain('peça para apagar');
    expect(aviso.find('button').exists()).toBe(false);
    expect(aviso.find('[data-pedir-ajuda]').exists()).toBe(true);
    const abrir = aviso.findComponent(RouterLinkStub);
    expect(abrir.attributes('aria-label')).toBe('Abrir WhatsApp Loja Sul');
    expect(abrir.props('to')).toEqual({
      name: 'settings_inbox_show',
      params: { accountId: '1', inboxId: 12 },
    });
  });

  it('fora do ar: "Tentar agora" continua, porque só relê', async () => {
    const wrapper = montar(
      Object.assign(new Error('fora'), { response: { status: 503 } })
    );
    await flushPromises();
    WhatsappHybridAPI.show.mockResolvedValue({ data: LIGADO });
    await wrapper.find('[data-tentar-agora]').trigger('click');
    await flushPromises();
    expect(WhatsappHybridAPI.show).toHaveBeenCalledTimes(2);
    nadaMudou();
  });

  // O QR Code venceu com a tela aberta: para quem muda, a tela pede outro sozinha; para quem só vê, não pede nada.
  describe.each([
    [true, 0],
    [false, 1],
  ])('o QR Code venceu (só vê: %s)', (soVer, pedidos) => {
    afterEach(() => vi.useRealTimers());

    it('pede outro QR Code só para quem muda', async () => {
      vi.useFakeTimers({ toFake: ['setInterval'] });
      WhatsappHybridAPI.reconnect.mockResolvedValue({ data: {} });
      const wrapper = montar(
        { available: true, status: 'SCAN_QR_CODE', qr: 'abc' },
        { soVer }
      );
      await flushPromises();
      WhatsappHybridAPI.show.mockResolvedValue({
        data: { available: true, status: 'failed' },
      });
      vi.advanceTimersByTime(3000);
      await flushPromises();
      expect(WhatsappHybridAPI.reconnect).toHaveBeenCalledTimes(pedidos);
      wrapper.unmount();
    });
  });

  // Celular de tela pequena abre no modo código: para quem muda, a tela pede o código sozinha; para quem só vê, não.
  describe.each([
    [true, 0],
    [false, 1],
  ])('modo código (só vê: %s)', (soVer, pedidos) => {
    const matchMediaAntes = window.matchMedia;
    beforeEach(() => {
      window.matchMedia = vi.fn(() => ({ matches: true }));
    });
    afterEach(() => {
      window.matchMedia = matchMediaAntes;
    });

    it('pede o código só para quem muda', async () => {
      WhatsappHybridAPI.requestCode.mockResolvedValue({ data: {} });
      const wrapper = montar(
        { available: true, status: 'SCAN_QR_CODE', qr: 'abc' },
        { soVer }
      );
      await flushPromises();
      expect(WhatsappHybridAPI.requestCode).toHaveBeenCalledTimes(pedidos);
      wrapper.unmount();
    });
  });

  // #3763: a tela conta os "Peça a…" montados, para o aviso do cabeçalho não repetir o "Escrever para".
  it.each([
    ['caiu', { ...LIGADO, connected: false, status: 'failed' }, 1],
    [
      'outro número',
      { ...LIGADO, same_number: false, phone: '+5511900000002' },
      1,
    ],
    ['falta o aceite', { ...LIGADO, risk_accepted: false }, 1],
    ['ligado', LIGADO, 0],
  ])('conta o pedido na tela (%s)', async (_nome, dados, total) => {
    let contados = 0;
    const wrapper = montar(dados, {
      somar: passo => {
        contados += passo;
      },
    });
    await flushPromises();
    expect(contados).toBe(total);
    wrapper.unmount();
    expect(contados).toBe(0);
  });

  it('quem muda continua com tudo (a mesma tela, sem só ver)', async () => {
    const wrapper = montar(
      { available: true, status: 'not_connected' },
      { soVer: false }
    );
    await flushPromises();
    expect(wrapper.find('[data-botao-conectar]').exists()).toBe(true);
    expect(wrapper.find('[data-peca-a-quem-muda]').exists()).toBe(false);
    expect(wrapper.find('[data-sem-business]').exists()).toBe(true);
  });
});
