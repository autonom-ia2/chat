import { computed, nextTick, ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { declararContexto } from 'dashboard/composables/useContextoDaTela';
import { usePassosDoGuia } from 'dashboard/composables/usePassosDoGuia';
import { useAutonomiaGuideStore } from 'dashboard/store/modules/autonomiaGuide';
import { useCallsStore } from 'dashboard/stores/calls';
import { useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { emitter } from 'shared/helpers/mitt';
import AutonomiaGuideContainer from '../../AutonomiaGuideContainer.vue';
import GuiaNaTela from '../../GuiaNaTela.vue';
import { useTelaComGuia } from '../../telaComGuia';
import { acompanharTelaEmUso } from '../../telaEmUso';
import { useVozDoGuia } from '../useVozDoGuia';
import { usePainelDoGuia } from 'dashboard/composables/usePainelDoGuia';
import VozNaTela from '../VozNaTela.vue';
import MicrofoneDesligado from '../MicrofoneDesligado.vue';
import GuideResposta from '../../GuideResposta.vue';

// #4086 — a conversa por voz dentro do painel e da tela de verdade: só o GPT-Live, o microfone e a rede são de mentira.
const falso = vi.hoisted(() => ({
  push: vi.fn(),
  rota: {
    name: 'home',
    path: '/app/accounts/1/home',
    meta: {},
    params: {},
    query: {},
  },
  ligarVoz: vi.fn(),
  pedirMicrofone: vi.fn(),
}));
vi.mock('vue-i18n', () => ({
  // A ação que a voz apresenta aparece, para conferir de qual delas ela fala; e o botão que ela manda tocar de novo.
  useI18n: () => ({
    t: (chave, { acao, acoes, mudou, botao } = {}) => {
      const dentro =
        acao || acoes || mudou || (chave.endsWith('.NAO_FOI') && botao);
      return dentro ? `${chave}(${dentro})` : chave;
    },
    locale: { value: 'pt_BR' },
  }),
  I18nT: { template: '<span />' },
}));
vi.mock('vue-router', async () => {
  const { reactive } = await vi.importActual('vue');
  falso.rota = reactive(falso.rota);
  return {
    NavigationFailureType: { duplicated: 16 },
    isNavigationFailure: () => false,
    useRoute: () => falso.rota,
    useRouter: () => ({
      resolve: () => ({ matched: [{}], path: '/x' }),
      currentRoute: { value: { path: '/app/accounts/1/home' } },
      push: falso.push,
      replace: vi.fn(),
      afterEach: () => () => {},
    }),
  };
});
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
let mockAberto;
vi.mock('dashboard/composables/usePainelDoGuia', () => ({
  usePainelDoGuia: () => {
    mockAberto = mockAberto || ref(true);
    return {
      aberto: mockAberto,
      abrir: () => {
        mockAberto.value = true;
      },
      fechar: () => {
        mockAberto.value = false;
      },
    };
  },
}));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: getter =>
    ref(
      {
        'accounts/getAccount': () => ({ autonomia_guide_available: true }),
        'accounts/isFeatureEnabledonAccount': () => true,
        'accounts/isRTL': false,
        getCurrentAccountId: 1,
        getCurrentUser: { name: 'Carla Dias' },
      }[getter]
    ),
}));
vi.mock('dashboard/api/centralDeAjuda', () => ({
  default: { get: async () => ({ data: { capitulos: [] } }) },
}));
vi.mock('dashboard/api/autonomiaGuide', () => ({
  default: {
    chat: vi.fn(),
    resposta: vi.fn(),
    executarAcao: vi.fn(),
    recusarAcao: vi.fn(() => Promise.resolve()),
    conversaAtual: async () => ({ data: {} }),
  },
}));
vi.mock('../../useAvisosNaConversa', () => ({ useAvisosNaConversa: vi.fn() }));
vi.mock('../../useAvisosDoGuia', () => ({
  useAvisosDoGuia: () => ({ quantidade: ref(0), carregar: vi.fn() }),
}));
vi.mock('../ligarVoz', async original => ({
  ...(await original()),
  ligarVoz: opcoes => falso.ligarVoz(opcoes),
  pedirMicrofone: () => falso.pedirMicrofone(),
}));
vi.mock('../falaGravada', () => ({
  FALAS: { OI: 'oi', PERMITIR: 'permitir', VOLTEI: 'voltei' },
  falarGravada: async () => {},
  calarGravada: () => {},
}));

const global = {
  mocks: { $t: chave => chave },
  directives: { onClickOutside: {}, dompurifyHtml: {} },
};
const { estado, desligar } = useVozDoGuia();
const store = useAutonomiaGuideStore();
const naTela = seletor => document.querySelector(seletor);
const tocar = async seletor => {
  const el = naTela(seletor);
  ['pointerdown', 'mousedown', 'mouseup', 'click'].forEach(tipo =>
    el.dispatchEvent(new MouseEvent(tipo, { bubbles: true, composed: true }))
  );
  await flushPromises();
};
const quadro = async () => {
  await new Promise(resolve => {
    requestAnimationFrame(() => requestAnimationFrame(resolve));
  });
  await flushPromises();
};

describe('a conversa por voz no painel do Guia', () => {
  let montados;
  let daVoz;
  let contar;
  let pararDeAcompanhar;
  const montar = (componente, opcoes = {}) => {
    const montado = mount(componente, {
      attachTo: document.body,
      global,
      ...opcoes,
    });
    montados.push(montado);
    return montado;
  };

  beforeEach(() => {
    setActivePinia(createPinia());
    montados = [];
    mockAberto = mockAberto || ref(true);
    mockAberto.value = true;
    vi.stubGlobal('Audio', function Som() {});
    vi.stubGlobal('MediaRecorder', function Gravador() {});
    Object.defineProperty(navigator, 'mediaDevices', {
      configurable: true,
      value: { getUserMedia: vi.fn() },
    });
    Object.defineProperty(navigator, 'permissions', {
      configurable: true,
      value: { query: async () => ({ state: 'granted' }) },
    });
    Element.prototype.getClientRects = () => [{}];
    HTMLDialogElement.prototype.showModal = function abrir() {
      this.setAttribute('open', '');
    };
    HTMLDialogElement.prototype.close = function fechar() {
      this.removeAttribute('open');
    };
    falso.push.mockReset();
    falso.pedirMicrofone.mockReset().mockResolvedValue({
      getTracks: () => [],
      getAudioTracks: () => [],
    });
    falso.ligarVoz.mockReset().mockImplementation(async opcoes => {
      daVoz = opcoes;
      contar = vi.fn();
      return { escrever: vi.fn(), contar, encerrar: vi.fn() };
    });
    AutonomiaGuideAPI.chat.mockReset().mockResolvedValue({
      data: { id: 'pedido-1', status: 'pending' },
    });
    pararDeAcompanhar = acompanharTelaEmUso();
  });
  afterEach(() => {
    desligar();
    montados.forEach(montado => montado.unmount());
    pararDeAcompanhar();
    usePassosDoGuia().tirar();
    store.reset();
    document.body.innerHTML = '';
    falso.rota.meta = {};
    delete Element.prototype.getClientRects;
    vi.unstubAllGlobals();
    Date.now.mockRestore?.();
  });

  const passouOToqueDuplo = () => {
    const depois = Date.now() + 700;
    vi.spyOn(Date, 'now').mockReturnValue(depois);
  };

  const responder = dados =>
    AutonomiaGuideAPI.resposta.mockReset().mockResolvedValue({
      data: { status: 'done', available: true, text: 'Pronto.', ...dados },
    });
  const conversar = async () => {
    montar(GuiaNaTela);
    montar(VozNaTela);
    await flushPromises();
    await tocar('[data-conversar]');
  };

  it('entrou nos Primeiros passos conversando: a barra e o painel saem, e o microfone desliga', async () => {
    const parar = vi.fn();
    falso.pedirMicrofone.mockResolvedValue({
      getTracks: () => [{ stop: parar }],
      getAudioTracks: () => [],
    });
    responder();
    await conversar();
    expect(estado.situacao).toBe('ligada');

    mockAberto.value = true;
    const passos = montar({
      template: '<div />',
      setup: () => useTelaComGuia(),
    });
    await flushPromises();
    expect(estado.situacao).toBe('desligada');
    expect(parar).toHaveBeenCalled();
    expect(naTela('[data-frase]')).toBeNull();
    expect(naTela('[data-conversar]')).toBeNull();

    montados = montados.filter(montado => montado !== passos);
    passos.unmount();
    await flushPromises();
    expect(estado.situacao).toBe('desligada');
    expect(naTela('[data-conversar]')).not.toBeNull();
  });

  it('escreveu sem internet e mudou de seleção: o Guia recebe a de quando ela pediu, também no "Tentar de novo"', async () => {
    const ids = ref([1, 2, 3]);
    montar({
      template: '<div />',
      setup: () =>
        declararContexto({
          selecionados: computed(() => ({
            recurso: 'crm/cards',
            ids: ids.value,
          })),
        }),
    });
    AutonomiaGuideAPI.chat.mockRejectedValueOnce(new Error('caiu'));
    responder();
    await conversar();
    const semInternet = vi.spyOn(navigator, 'onLine', 'get');
    semInternet.mockReturnValue(false);
    window.dispatchEvent(new Event('offline'));
    useVozDoGuia().escrever('Mova esses para Cotação');
    ids.value = [9];
    await flushPromises();
    expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();

    daVoz.aoAcabar('caiu');
    semInternet.mockRestore();
    window.dispatchEvent(new Event('online'));
    await flushPromises();
    const [enviado] = AutonomiaGuideAPI.chat.mock.calls[0];
    expect(enviado.message).toBe('Mova esses para Cotação');
    expect(enviado.tela.selecionados.ids).toEqual([1, 2, 3]);

    mockAberto.value = true;
    await flushPromises();
    [...document.querySelectorAll('[data-guia-painel] button')]
      .find(botao => botao.textContent.includes('AUTONOMIA_GUIDE.RETRY'))
      .click();
    await flushPromises();
    const [deNovo] = AutonomiaGuideAPI.chat.mock.calls[1];
    expect(deNovo.pedidoId).toBe(enviado.pedidoId);
    expect(deNovo.tela.selecionados.ids).toEqual([1, 2, 3]);
  });

  describe('falou, e a internet caiu (#4189: o painel também manda de novo)', () => {
    const { chat } = AutonomiaGuideAPI;
    let semInternet;
    let cai;
    let fala;
    const caiu = new Error('caiu');
    const internet = async ligada => {
      semInternet.mockReturnValue(ligada);
      window.dispatchEvent(new Event(ligada ? 'online' : 'offline'));
      await flushPromises();
    };
    const baloes = () =>
      store.messages.map(({ message, message_type: quem }) => [
        quem,
        message.content,
      ]);
    const recados = () =>
      contar.mock.calls.map(([recado]) => recado).join('\n');
    // O servidor faz uma vez só o que chega com o mesmo número: aqui se confere que é sempre o mesmo.
    const umNumeroSo = () =>
      expect(
        new Set(chat.mock.calls.map(([{ pedidoId }]) => pedidoId)).size
      ).toBe(1);
    const CERTO = [
      ['user', 'Cria um funil'],
      ['assistant', 'Pronto.'],
    ];

    beforeEach(async () => {
      vi.useFakeTimers({ shouldAdvanceTime: true });
      semInternet = vi.spyOn(navigator, 'onLine', 'get').mockReturnValue(true);
      responder();
      await conversar();
      chat.mockImplementationOnce(
        () =>
          new Promise((_, naoDeu) => {
            cai = naoDeu;
          })
      );
      fala = daVoz.perguntar('Cria um funil', vi.fn());
      fala.catch(() => {});
      await flushPromises();
    });
    afterEach(() => {
      semInternet.mockRestore();
      vi.useRealTimers();
    });
    const esperarResposta = async () => {
      await vi.advanceTimersByTimeAsync(5000);
      await flushPromises();
    };

    it('a voz caiu junto: sai uma vez só na volta, e a voz conta que ficou pronto', async () => {
      await internet(false);
      cai(caiu);
      await flushPromises();
      daVoz.aoAcabar('caiu');
      await internet(true);
      await esperarResposta();
      expect(chat).toHaveBeenCalledTimes(2);
      umNumeroSo();
      expect(baloes()).toEqual(CERTO);
      expect(recados()).toContain('Pronto.');
      expect(recados()).not.toContain('não deu certo');
    });

    it('a internet voltou antes de a voz cair: também uma vez só', async () => {
      await internet(false);
      cai(caiu);
      // A voz segue ligada: o pedido vai sozinho, e ela não diz que falhou nem convida a pedir de novo.
      await expect(fala).resolves.toBeNull();
      expect(estado.guardou).toBe(true);
      await internet(true);
      await esperarResposta();
      expect(chat).toHaveBeenCalledTimes(2);
      umNumeroSo();
      expect(baloes()).toEqual(CERTO);
      expect(estado.guardou).toBe(false);
    });

    it('a internet voltou antes de a primeira ida cair: a voz não diz que falhou', async () => {
      await internet(false);
      await internet(true);
      cai(caiu);
      await esperarResposta();
      expect(chat).toHaveBeenCalledTimes(2);
      umNumeroSo();
      expect(baloes()).toEqual(CERTO);
      await expect(fala).resolves.toBe('Pronto.');
    });

    it('caiu de novo na volta: continua o mesmo pedido, um balão', async () => {
      await internet(false);
      cai(caiu);
      await flushPromises();
      daVoz.aoAcabar('caiu');
      chat.mockRejectedValueOnce(caiu);
      await internet(true);
      await internet(false);
      await internet(true);
      await esperarResposta();
      umNumeroSo();
      expect(baloes()).toEqual(CERTO);
    });

    it('ela tocou em "Tentar de novo" na mesma hora: uma vez só', async () => {
      await internet(false);
      cai(caiu);
      await flushPromises();
      mockAberto.value = true;
      await flushPromises();
      semInternet.mockReturnValue(true);
      naTela('[data-tentar-de-novo]').click();
      window.dispatchEvent(new Event('online'));
      await esperarResposta();
      expect(chat).toHaveBeenCalledTimes(2);
      umNumeroSo();
      expect(baloes()).toEqual(CERTO);
    });

    it('o pedido chegou, e a resposta é que se perdeu: nada é mandado de novo', async () => {
      fala = null;
      cai(caiu);
      await flushPromises();
      store.reset();
      await flushPromises();
      chat.mockClear();
      AutonomiaGuideAPI.resposta.mockRejectedValueOnce(caiu);
      fala = daVoz.perguntar('Cria um funil', vi.fn());
      fala.catch(() => {});
      await internet(false);
      await esperarResposta();
      daVoz.aoAcabar('caiu');
      expect(baloes()[1]).toEqual(['assistant', 'AUTONOMIA_GUIDE.ERROR']);
      await internet(true);
      await esperarResposta();
      expect(chat).toHaveBeenCalledTimes(1);
      expect(baloes()).toEqual(CERTO);
      expect(recados()).not.toContain('não deu certo');
    });
  });

  it('com um cartão à espera, o botão forte é o dele, e não o Conversar', async () => {
    montar(AutonomiaGuideContainer);
    await flushPromises();
    const forte = () =>
      naTela('[data-conversar]').className.includes('bg-n-blue-11');
    expect(forte()).toBe(true);
    const { id } = store.addAssistantMessage({
      content: 'Confira.',
      acao: {
        nome: 'DELETE labels/:id',
        dados: {},
        descricao: { frase: 'Apagar?' },
      },
    });
    await flushPromises();
    expect(forte()).toBe(false);
    store.marcarAcao(id, 'cancelada');
    await flushPromises();
    expect(forte()).toBe(true);
  });

  it('o painel vazio tem a saudação, Conversar e o campo, sem o microfone pequeno', async () => {
    montar(AutonomiaGuideContainer);
    await flushPromises();
    expect(naTela('[data-oi-do-guia]')).not.toBeNull();
    expect(naTela('[data-conversar]')).not.toBeNull();
    expect(naTela('[data-sugestao]')).toBeNull();
    expect(naTela('textarea').placeholder).toBe('GUIA_VOZ.PAINEL.OU_ESCREVA');
    expect(naTela('form button[type="submit"]')).toBeNull();
    expect(naTela('[aria-label="AUTONOMIA_GUIDE.VOICE.START"]')).toBeNull();
  });

  it('a conversa embutida numa tela fica como é', async () => {
    montar(AutonomiaGuideContainer, { props: { embutido: true } });
    await flushPromises();
    expect(naTela('[data-conversar]')).toBeNull();
    expect(naTela('[data-sugestao]')).not.toBeNull();
    expect(naTela('[aria-label="AUTONOMIA_GUIDE.VOICE.START"]')).not.toBeNull();
  });

  it('na conversa embutida, o recado da voz recusada fica quando a da automação reabre', async () => {
    AutonomiaGuideAPI.conversaDaAutomacao = vi.fn().mockResolvedValue({
      data: {
        id: 9,
        turnos: [
          {
            pedido_id: 'p9',
            pergunta: 'Agradece o cliente',
            status: 'done',
            resposta: 'Montei.',
          },
        ],
      },
    });
    falso.pedirMicrofone.mockRejectedValue(new Error('negado'));
    montar(VozNaTela);
    await useVozDoGuia().conversar();
    const embutida = montar(AutonomiaGuideContainer, {
      props: {
        embutido: true,
        automacaoId: 7,
        automacaoDoMotor: true,
        vozRecusada: true,
      },
    });
    await flushPromises();
    expect(document.body.textContent).toContain('Agradece o cliente');
    expect(naTela('[data-microfone-desligado]')).not.toBeNull();
    expect(
      embutida
        .findComponent(MicrofoneDesligado)
        .findComponent(GuideResposta)
        .props('message').content
    ).toBe('GUIA_VOZ.MICROFONE.DESLIGADO_NO_MEIO');
    // O microfone do campo também não gravaria: ele volta com a conversa.
    const gravar = '[aria-label="AUTONOMIA_GUIDE.VOICE.START"]';
    expect(naTela(gravar)).toBeNull();
    expect(naTela('textarea').placeholder).toBe('GUIA_VOZ.PAINEL.ESCREVA');

    store.addUserMessage('Deixa mais curta');
    await flushPromises();
    expect(naTela('[data-microfone-desligado]')).toBeNull();
    expect(naTela(gravar)).not.toBeNull();
  });

  it('a voz que não abre leva ao Guia escrito, com o recado e o campo pronto', async () => {
    vi.useFakeTimers();
    falso.ligarVoz.mockRejectedValue(
      Object.assign(new Error('caiu'), { recusada: true })
    );
    await conversar();
    await vi.advanceTimersByTimeAsync(3000);
    vi.useRealTimers();
    await flushPromises();
    expect(estado.situacao).toBe('desligada');
    expect(naTela('[data-barra-da-voz]')).toBeNull();
    expect(naTela('[data-microfone-desligado]')).not.toBeNull();
    expect(naTela('[data-conversar]').className).not.toContain('bg-n-blue-11');
    expect(naTela('textarea').placeholder).toBe('GUIA_VOZ.PAINEL.ESCREVA');
  });

  it('Conversar tira o painel da frente e põe a barra', async () => {
    await conversar();
    expect(estado.situacao).toBe('ligada');
    expect(naTela('[data-guia-painel]')).toBeNull();
    expect(naTela('[data-guia-na-tela] [data-barra-da-voz]')).not.toBeNull();
  });

  it('sem microfone, volta ao painel com o recado; na segunda vez, com os passos', async () => {
    falso.pedirMicrofone.mockRejectedValue(new Error('negado'));
    await conversar();
    await nextTick();
    expect(naTela('[data-microfone-desligado]')).not.toBeNull();
    expect(naTela('[data-passos-do-microfone]')).toBeNull();
    expect(document.activeElement).toBe(naTela('textarea'));

    await tocar('[data-conversar]');
    expect(naTela('[data-passos-do-microfone]')).not.toBeNull();

    // Ela escreveu: a conversa segue, e o recado não fica para trás.
    responder();
    const campo = naTela('textarea');
    campo.value = 'cria um funil';
    campo.dispatchEvent(new Event('input'));
    await nextTick();
    await tocar('form button[type="submit"]');
    expect(naTela('[data-microfone-desligado]')).toBeNull();

    await tocar('[data-conversar]');
    expect(naTela('[data-passos-do-microfone]')).not.toBeNull();
  });

  describe('o pedido falado', () => {
    const FUNIS = { route_name: 'labels_list', params: {} };
    beforeEach(() => vi.useFakeTimers({ shouldAdvanceTime: true }));
    afterEach(() => vi.useRealTimers());
    const pedir = async () => {
      responder({ navigations: [FUNIS] });
      const resposta = daVoz.perguntar('Cria um funil', vi.fn());
      await vi.advanceTimersByTimeAsync(6000);
      return resposta;
    };

    it('vai pelo mesmo caminho do texto, e a tela abre sozinha', async () => {
      await conversar();
      expect(await pedir()).toBe('Pronto.');
      expect(AutonomiaGuideAPI.chat.mock.calls[0][0].message).toBe(
        'Cria um funil'
      );
      expect(falso.push).toHaveBeenCalledTimes(1);
    });

    it('com o Guia trabalhando em outra aba, a voz conta a resposta das duas', async () => {
      AutonomiaGuideAPI.chat.mockResolvedValue({
        data: { id: 'meu', status: 'pending', junto_de: 'da-outra-aba' },
      });
      await conversar();
      expect(await pedir()).toBe('Pronto.');
      expect(AutonomiaGuideAPI.resposta.mock.calls[0][0]).toBe('da-outra-aba');
      expect(store.messages[0].trabalho).toBe('da-outra-aba');
    });

    it('tirou a etiqueta da tela: só o pedido falado seguinte vai sem ela', async () => {
      await conversar();
      mockAberto.value = true;
      await flushPromises();
      montados[0]
        .findComponent({ name: 'GuideEtiquetaTela' })
        .vm.$emit('remover');
      await pedir();
      await pedir();
      const telas = AutonomiaGuideAPI.chat.mock.calls.map(([{ tela }]) => tela);
      expect(telas).toEqual([undefined, expect.any(Object)]);
    });

    it('com a pessoa no meio de um formulário, conta mas não troca a tela', async () => {
      await conversar();
      const campo = document.createElement('input');
      document.body.appendChild(campo);
      campo.dispatchEvent(new Event('beforeinput', { bubbles: true }));
      campo.value = 'cliente novo';
      campo.dispatchEvent(new Event('input', { bubbles: true }));
      expect(await pedir()).toBe('Pronto.');
      expect(falso.push).not.toHaveBeenCalled();
    });

    it('o que ela começou a escrever na barra não segura a tela', async () => {
      await conversar();
      await tocar('[data-escrever]');
      const campo = naTela('[data-barra-da-voz] input');
      campo.dispatchEvent(new Event('beforeinput', { bubbles: true }));
      campo.value = 'Muda também';
      campo.dispatchEvent(new Event('input', { bubbles: true }));
      await pedir();
      expect(falso.push).toHaveBeenCalledTimes(1);
    });
  });

  it('a barra entra na janela nativa, e tocar nela não fecha o formulário', async () => {
    await conversar();
    const fechou = vi.fn();
    const janela = montar(Dialog, {
      props: { onClose: fechou },
      slots: { default: '<input id="nome" />' },
      global: { ...global, stubs: { teleport: false } },
    });
    janela.vm.open();
    await quadro();
    expect(naTela('dialog [data-barra-da-voz]')).not.toBeNull();
    await tocar('dialog [data-escrever]');
    expect(fechou).not.toHaveBeenCalled();

    janela.vm.close();
    await quadro();
    expect(naTela('dialog [data-barra-da-voz]')).toBeNull();
    expect(naTela('[data-barra-da-voz]')).not.toBeNull();
  });

  it('no celular, a barra da voz toma o lugar da dos passos, que volta depois', async () => {
    const largura = window.innerWidth;
    window.innerWidth = 390;
    window.dispatchEvent(new Event('resize'));
    await conversar();
    usePassosDoGuia().guardar({
      texto: '1. Toque.',
      enderecos: [falso.rota.path],
    });
    await nextTick();
    expect(naTela('[data-guia-passos]')).toBeNull();
    desligar();
    await nextTick();
    expect(naTela('[data-guia-passos]')).not.toBeNull();
    window.innerWidth = largura;
    window.dispatchEvent(new Event('resize'));
  });

  describe('o cartão que espera o toque', () => {
    const RECUSOU = {
      response: { status: 422, data: { error: 'O canal está desligado.' } },
    };
    const MANDAR = { nome: 'x', dados: {}, descricao: { frase: 'Mandar?' } };
    const propor = async () => {
      store.addUserMessage('Manda para a Rita');
      await nextTick();
      store.addAssistantMessage({ content: 'Confira.', acao: MANDAR });
      await nextTick();
    };
    const cartao = () => naTela('[data-cartao-da-voz]');

    it('mostra o que foi proposto nesta conversa por voz', async () => {
      await conversar();
      await propor();
      expect(cartao()).not.toBeNull();
    });

    it('a campanha confirma no Guia escrito, que abre sozinho, e a voz aponta para lá', async () => {
      await conversar();
      expect(naTela('[data-guia-painel]')).toBeNull();
      store.addUserMessage('Dispara a campanha');
      await nextTick();
      store.addAssistantMessage({
        content: 'Confira.',
        acao: { ...MANDAR, nome: 'POST whatsapp_api_campaigns/:id/resume' },
      });
      await flushPromises();
      expect(falso.push).not.toHaveBeenCalled();

      expect(cartao()).toBeNull();
      expect(naTela('[data-guia-painel]').textContent).toContain(
        'AUTONOMIA_GUIDE.ACTION.CONFIRM'
      );
      expect(naTela('[data-barra-da-voz]')).not.toBeNull();
      expect(contar).toHaveBeenLastCalledWith('GUIA_VOZ.PARA_A_VOZ.NO_PAINEL');
    });

    it.each([
      ['MOVED', { conversa_id: 12 }],
      ['MOVED_DONE', { tela: { route_name: 'x', params: {} } }],
      ['MOVED_GONE', {}],
    ])(
      'o pedido mudou em outra conversa (%s): a voz diz o mesmo que a tela, e o painel abre',
      async (frase, resposta) => {
        AutonomiaGuideAPI.executarAcao.mockReset().mockRejectedValueOnce({
          response: {
            status: 409,
            data: { acao_estado: 'corrigida', error: 'x', ...resposta },
          },
        });
        await conversar();
        await propor();
        store.definirConversa(9);
        expect(usePainelDoGuia().aberto.value).toBe(false);
        contar.mockClear();
        await tocar('[data-pode-fazer]');
        expect(contar.mock.calls).toEqual([
          [`GUIA_VOZ.PARA_A_VOZ.MUDOU(AUTONOMIA_GUIDE.ACTION.${frase})`],
        ]);
        expect(usePainelDoGuia().aberto.value).toBe(true);
      }
    );

    describe('a campanha no painel', () => {
      const CAMPANHA = {
        ...MANDAR,
        nome: 'POST campaigns/:id/resume',
        descricao: { frase: 'Mandar?', aviso: 'Não tem volta.' },
      };
      const pedirCampanha = async (acao = CAMPANHA) => {
        await conversar();
        store.addUserMessage('Dispara a campanha', { idDoEnvio: 'p1' });
        await nextTick();
        store.addAssistantMessage({
          content: 'Confira.',
          acao,
          pedidoId: 'p1',
        });
        await flushPromises();
      };
      const botao = () =>
        [...document.querySelectorAll('[data-cartao-acao] button')].find(el =>
          el.textContent.includes('AUTONOMIA_GUIDE.ACTION.CONFIRM')
        );
      const campo = () => naTela('[data-campo-do-painel]');

      it('o toque no painel aparece na barra, e a voz conta no que deu', async () => {
        let responderAcao;
        AutonomiaGuideAPI.executarAcao.mockReset().mockReturnValue(
          new Promise(ok => {
            responderAcao = ok;
          })
        );
        await pedirCampanha();
        contar.mockClear();
        botao().click();
        await flushPromises();
        expect(naTela('[data-frase]').textContent).toContain(
          'GUIA_VOZ.CARTAO.FAZENDO'
        );
        expect(naTela('[data-cartao-acao]').textContent).toContain(
          'Não tem volta.'
        );
        responderAcao({ data: { mensagem: 'Disparada.' } });
        await flushPromises();
        expect(contar.mock.calls).toEqual([
          ['GUIA_VOZ.PARA_A_VOZ.DEPOIS_DO_TOQUE'],
        ]);
        // Depois de feita, o que fica é o resultado.
        expect(botao()).toBeUndefined();
        expect(naTela('[data-cartao-acao]').textContent).toContain(
          'Disparada.'
        );
      });

      it('no celular com o teclado aberto, o cabeçalho dá lugar à confirmação', async () => {
        const largura = window.innerWidth;
        window.innerWidth = 390;
        window.dispatchEvent(new Event('resize'));
        await pedirCampanha();
        const cabecalho = () => naTela('[data-guia-painel] .h-16');
        expect(cabecalho().style.display).toBe('');
        // Durante a voz, "Novo assunto" é o primeiro do menu, também depois do toque: o topo não pula.
        expect(naTela('[data-novo-assunto]')).toBeNull();
        await tocar('[data-mais]');
        const itens = [...document.querySelectorAll('[data-item-do-menu]')];
        expect(itens[0].dataset.itemDoMenu).toBe('reset');
        expect(itens.at(-1).dataset.itemDoMenu).toBe('anexar');
        await tocar('[data-mais]');
        naTela('[data-escrever]').click();
        const titulo = () =>
          naTela('[data-cartao-acao]').textContent.includes(
            'AUTONOMIA_GUIDE.ACTION_CARD.TITLE'
          );
        expect(titulo()).toBe(true);
        await flushPromises();
        expect(cabecalho().style.display).toBe('none');
        // Ficam o que vai sair, o que ela precisa saber antes do "Sim" e os dois botões.
        expect(titulo()).toBe(false);
        expect(naTela('[data-o-que-muda]').textContent).toContain('Mandar?');
        expect(naTela('[data-sem-desfazer]')).not.toBeNull();
        // Uma frase comprida rola por dentro, sem empurrar o aviso para fora da tela.
        expect([...naTela('[data-junto-do-botao]').classList]).toContain(
          'overflow-y-auto'
        );
        [...document.querySelectorAll('[data-cartao-acao] button')]
          .find(el => el.textContent.includes('GUIA_VOZ.CARTAO.AGORA_NAO'))
          .click();
        await flushPromises();
        expect(naTela('[data-novo-assunto]')).toBeNull();
        window.innerWidth = largura;
        window.dispatchEvent(new Event('resize'));
      });

      it('com o teclado aberto e algo faltando, o que falta toma o lugar da frase', async () => {
        const largura = window.innerWidth;
        window.innerWidth = 390;
        window.dispatchEvent(new Event('resize'));
        await conversar();
        store.addUserMessage('Dispara a campanha');
        await nextTick();
        store.addAssistantMessage({
          content: 'Falta quem recebe.',
          acao: {
            ...CAMPANHA,
            descricao: {
              frase: 'Mandar?',
              conserto: { rotulo: 'Dizer quem recebe', falta: 'Falta gente.' },
            },
          },
        });
        await flushPromises();
        const cartaoNoPainel = () => naTela('[data-cartao-acao]').textContent;
        expect(cartaoNoPainel()).toContain('Mandar?');
        naTela('[data-escrever]').click();
        await flushPromises();
        expect(cartaoNoPainel()).not.toContain('Mandar?');
        expect(cartaoNoPainel()).toContain('Falta gente.');
        expect(cartaoNoPainel()).toContain('Dizer quem recebe');
        window.innerWidth = largura;
        window.dispatchEvent(new Event('resize'));
      });

      it('enquanto espera, só a barra tem onde escrever; decidida, o campo volta', async () => {
        await pedirCampanha();
        expect(campo().style.display).toBe('none');
        const texto = campo().querySelector('textarea');
        Object.defineProperty(texto, 'scrollHeight', {
          get: () => (campo().style.display ? 0 : 48),
        });
        store.marcarAcao(store.messages.at(-1).id, 'cancelada');
        await flushPromises();
        expect(campo().style.display).toBe('');
        expect(texto.style.height).toBe('48px');
      });

      it('o que ela já digitava no painel não some com a confirmação', async () => {
        await conversar();
        mockAberto.value = true;
        await flushPromises();
        const doPainel = naTela('[data-campo-do-painel] textarea');
        doPainel.value = 'E também';
        doPainel.dispatchEvent(new Event('input'));
        store.addUserMessage('Dispara a campanha');
        await nextTick();
        store.addAssistantMessage({ content: 'Confira.', acao: CAMPANHA });
        await flushPromises();
        expect(botao()).toBeDefined();
        expect(campo().style.display).toBe('');

        // Apagou tudo para reescrever: o campo só sai quando ela sai dele.
        doPainel.focus();
        doPainel.value = '';
        doPainel.dispatchEvent(new Event('input'));
        await flushPromises();
        expect(campo().style.display).toBe('');
        // O toque no clipe não tira o foco do texto: sem isso o campo sairia antes do clique.
        const toque = new MouseEvent('mousedown', {
          bubbles: true,
          cancelable: true,
        });
        campo().querySelector('form button').dispatchEvent(toque);
        expect(toque.defaultPrevented).toBe(true);
        doPainel.blur();
        await flushPromises();
        expect(campo().style.display).toBe('none');
      });

      it('o anexo vai para o menu enquanto o campo está fora', async () => {
        await pedirCampanha();
        const escolher = vi.spyOn(HTMLInputElement.prototype, 'click');
        const doMenu = () =>
          [...document.querySelectorAll('[role="menuitem"]')].find(el =>
            el.textContent.includes('AUTONOMIA_GUIDE.FILE.ATTACH')
          );
        await tocar('[aria-haspopup="menu"]');
        const itens = document.querySelectorAll('[role="menuitem"]');
        expect(itens).toHaveLength(4);
        expect(itens[3]).toBe(doMenu());
        doMenu().click();
        expect(escolher.mock.contexts.map(({ type }) => type)).toEqual([
          'file',
        ]);
        escolher.mockRestore();

        store.marcarAcao(store.messages.at(-1).id, 'cancelada');
        await flushPromises();
        await tocar('[aria-haspopup="menu"]');
        expect(doMenu()).toBeUndefined();
      });

      it.each([
        ['ainda esperava o toque', false, 'FICOU_DE_LADO'],
        ['já tinha sido confirmada', true, 'FICOU_NO_HISTORICO'],
      ])(
        'Novo assunto com a campanha que %s: a tela limpa e a voz fica sabendo',
        async (_, confirmada, recado) => {
          AutonomiaGuideAPI.executarAcao
            .mockReset()
            .mockReturnValue(new Promise(() => {}));
          await pedirCampanha();
          if (confirmada) botao().click();
          await flushPromises();
          contar.mockClear();
          const novoAssunto = [...document.querySelectorAll('button')].find(
            el => el.textContent.includes('AUTONOMIA_GUIDE.HEADER.NEW')
          );
          novoAssunto.click();
          await flushPromises();
          expect(naTela('[data-cartao-acao]')).toBeNull();
          expect(estado.situacao).toBe('ligada');
          expect(contar.mock.calls).toEqual([
            [`GUIA_VOZ.PARA_A_VOZ.${recado}`],
          ]);
        }
      );

      it('reabrir a mesma conversa não muda nada: a barra segue com a campanha', async () => {
        AutonomiaGuideAPI.executarAcao
          .mockReset()
          .mockResolvedValue({ data: { mensagem: 'Disparada.' } });
        await pedirCampanha();
        contar.mockClear();
        store.hidratar({
          id: 3,
          turnos: [
            {
              pedido_id: 'p1',
              pergunta: 'Dispara a campanha',
              status: 'done',
              resposta: 'Confira.',
              acao: CAMPANHA,
              acao_estado: 'aguardando',
            },
          ],
        });
        await flushPromises();
        expect(contar).not.toHaveBeenCalled();
        botao().click();
        await flushPromises();
        expect(contar.mock.calls).toEqual([
          ['GUIA_VOZ.PARA_A_VOZ.DEPOIS_DO_TOQUE'],
        ]);
      });

      it('o resultado que chega em outra conversa por voz não é contado nela', async () => {
        let responderAcao;
        AutonomiaGuideAPI.executarAcao.mockReset().mockReturnValue(
          new Promise(ok => {
            responderAcao = ok;
          })
        );
        await pedirCampanha();
        botao().click();
        await flushPromises();
        desligar();
        await flushPromises();
        await tocar('[data-conversar]');
        contar.mockClear();
        responderAcao({ data: { mensagem: 'Disparada.' } });
        await flushPromises();
        expect(contar).not.toHaveBeenCalled();
      });

      it('fechou o Guia antes de confirmar: a barra traz de volta com um toque', async () => {
        await pedirCampanha();
        expect(naTela('[data-ver-confirmacao]')).toBeNull();
        contar.mockClear();
        mockAberto.value = false;
        await flushPromises();
        expect(naTela('[data-frase]').textContent).toContain(
          'GUIA_VOZ.FALTA_VER'
        );
        await tocar('[data-ver-confirmacao]');
        expect(botao()).toBeDefined();
        expect(naTela('[data-ver-confirmacao]')).toBeNull();
        expect(contar.mock.calls).toEqual([
          ['GUIA_VOZ.PARA_A_VOZ.FECHOU_O_PAINEL'],
          ['GUIA_VOZ.PARA_A_VOZ.NO_PAINEL'],
        ]);
      });

      it('com o painel já aberto, o cartão que chega mostra o botão que a voz manda tocar', async () => {
        await pedirCampanha();
        const lista = naTela('[role="log"]');
        Object.defineProperty(lista, 'scrollHeight', { value: 1000 });
        lista.scrollTop = 100;
        store.addAssistantMessage({ content: 'Confira.', acao: CAMPANHA });
        await flushPromises();
        expect(lista.scrollTop).toBe(1000);
      });

      it('falta algo na campanha: a voz pergunta o que falta, e o cartão sai quando ela responde', async () => {
        const conserto = {
          falta: 'Falta escolher quem vai receber.',
          rotulo: 'Dizer quem recebe',
          pedido: 'Quero dizer quem recebe.',
        };
        await conversar();
        store.addUserMessage('Dispara a campanha');
        await nextTick();
        store.addAssistantMessage({
          content: 'Falta dizer quem recebe.',
          acao: {
            ...CAMPANHA,
            descricao: { frase: 'Mandar?', aviso: 'Não tem volta.', conserto },
          },
          pedidoId: 'p1',
        });
        await flushPromises();
        expect(botao()).toBeUndefined();
        expect(naTela('[data-sem-desfazer]').textContent).toContain(
          conserto.falta
        );
        expect(contar).toHaveBeenLastCalledWith('GUIA_VOZ.PARA_A_VOZ.CONSERTO');
        expect(campo().style.display).toBe('none');

        // Disse não: nada ali manda a campanha incompleta.
        [...document.querySelectorAll('[data-cartao-acao] button')]
          .find(el => el.textContent.includes('AUTONOMIA_GUIDE.ACTION.CANCEL'))
          .click();
        await flushPromises();
        expect(naTela('[data-mudei-de-ideia]')).toBeNull();
        expect(naTela('[data-conserto]').textContent).toContain(
          conserto.rotulo
        );

        store.addUserMessage('Os clientes ativos');
        await flushPromises();
        expect(naTela('[data-conserto]')).toBeNull();
      });

      // #4085 — ela leu "às 10h" e só tocou às 10h20: nada sai sem ela escolher.
      describe('a hora marcada já passou', () => {
        const conserto = {
          falta: 'A hora marcada já passou.',
          rotulo: 'Escolher outra hora',
          pedido: 'Quero escolher outra hora para a campanha "Natal".',
          nao: 'Não mandar',
          mesmo_assim: 'Mandar agora',
          agora: true,
        };
        const PERGUNTA =
          'GUIA_VOZ.PARA_A_VOZ.HORA_PASSOU GUIA_VOZ.PARA_A_VOZ.HORA_PASSOU_BOTOES';
        const { executarAcao, recusarAcao, chat } = AutonomiaGuideAPI;
        const doCartao = rotulo =>
          [...document.querySelectorAll('[data-cartao-acao] button')].find(el =>
            el.textContent.includes(rotulo)
          );
        const frase = () => naTela('[data-frase]').textContent;
        const tocarTarde = async acao => {
          executarAcao.mockReset().mockRejectedValueOnce({
            response: {
              status: 422,
              data: {
                acao_estado: 'hora_passou',
                error: conserto.falta,
                descricao: { frase: 'Mandar às 10h.', conserto },
              },
            },
          });
          await pedirCampanha(acao);
          // O que ela disse antes do toque não responde à pergunta nova.
          store.addUserMessage('Espera, vou ver com o time.');
          await flushPromises();
          contar.mockClear();
          botao().click();
          await flushPromises();
        };

        it('nada sai: a voz pergunta, e o cartão mostra os três caminhos', async () => {
          await tocarTarde();
          expect(contar.mock.calls).toEqual([[PERGUNTA]]);
          expect(botao()).toBeUndefined();
          expect(naTela('[data-sem-desfazer]').textContent).toContain(
            conserto.falta
          );
          [conserto.rotulo, conserto.nao, conserto.mesmo_assim].forEach(
            rotulo => expect(doCartao(rotulo)).toBeDefined()
          );
          // Um "sim" falado não manda nada.
          Object.assign(estado, { quem: 'pessoa', frase: 'Sim, manda agora' });
          await flushPromises();
          expect(executarAcao).toHaveBeenCalledOnce();

          mockAberto.value = false;
          Object.assign(estado, { quem: null, frase: '', fase: 'ouvindo' });
          await flushPromises();
          expect(frase()).toContain('GUIA_VOZ.HORA_PASSOU');
          await tocar('[data-ver-confirmacao]');
          expect(doCartao(conserto.mesmo_assim)).toBeDefined();
        });

        it.each([
          ['já respondeu', true, 0],
          ['não respondeu', false, 1],
        ])(
          'fechou o Guia e voltou, e ela %s: a voz só pergunta o que falta responder',
          async (_, respondeu, vezes) => {
            await tocarTarde();
            if (respondeu) store.addUserMessage('Amanhã às 15h');
            await flushPromises();
            contar.mockClear();
            mockAberto.value = false;
            await flushPromises();
            mockAberto.value = true;
            await flushPromises();
            expect(
              contar.mock.calls.filter(([recado]) => recado === PERGUNTA)
            ).toHaveLength(vezes);
          }
        );

        it('"Mandar agora" vai uma vez só, e a voz conta no que deu', async () => {
          await tocarTarde();
          executarAcao.mockResolvedValue({
            data: {
              mensagem: 'Começa a sair em 5 minutos.',
              descricao: { frase: 'Mandar agora mesmo.' },
            },
          });
          contar.mockClear();
          // O segundo toque de um toque duplo no "Sim" cai aqui, e não vale.
          doCartao(conserto.mesmo_assim).click();
          await flushPromises();
          expect(executarAcao).toHaveBeenCalledOnce();

          passouOToqueDuplo();
          const mandar = doCartao(conserto.mesmo_assim);
          mandar.click();
          mandar.click();
          await flushPromises();
          expect(executarAcao).toHaveBeenCalledTimes(2);
          expect(executarAcao.mock.lastCall[0]).toMatchObject({
            pedidoId: 'p1',
            agora: true,
          });
          expect(contar.mock.calls).toEqual([
            ['GUIA_VOZ.PARA_A_VOZ.DEPOIS_DO_TOQUE'],
          ]);
          const cartaoNoPainel = naTela('[data-cartao-acao]').textContent;
          expect(cartaoNoPainel).toContain('Começa a sair em 5 minutos.');
          expect(cartaoNoPainel).not.toContain('10h');
        });

        it('"Não mandar": nada sai, e a voz não pergunta mais', async () => {
          await tocarTarde();
          recusarAcao.mockClear();
          contar.mockClear();
          passouOToqueDuplo();
          doCartao(conserto.nao).click();
          await flushPromises();
          expect(executarAcao).toHaveBeenCalledOnce();
          expect(recusarAcao).toHaveBeenCalledWith('p1');
          expect(contar.mock.calls).toEqual([['GUIA_VOZ.PARA_A_VOZ.RECUSOU']]);
          expect(doCartao(conserto.nao)).toBeUndefined();
        });

        it('"Escolher outra hora": o pedido segue pela voz, e o cartão sai', async () => {
          await tocarTarde();
          const escrita = vi.fn();
          falso.ligarVoz.mock.results[0].value.then(voz => {
            voz.escrever.mockImplementation(escrita);
          });
          await flushPromises();
          passouOToqueDuplo();
          doCartao(conserto.rotulo).click();
          await flushPromises();
          expect(escrita).toHaveBeenCalledWith(conserto.pedido);
          expect(chat).not.toHaveBeenCalled();
          store.addUserMessage(conserto.pedido);
          await flushPromises();
          expect(doCartao(conserto.mesmo_assim)).toBeUndefined();
          expect(executarAcao).toHaveBeenCalledOnce();
        });

        it('"Escolher outra hora" com outra campanha na fila: a próxima mantém os botões', async () => {
          const semPublico = {
            falta: 'Falta dizer quem recebe.',
            rotulo: 'Escolher quem recebe',
            pedido: 'Quero escolher quem recebe a campanha "Ano novo".',
          };
          const campanha = title => ({
            ...CAMPANHA,
            dados: { corpo: { title } },
          });
          await tocarTarde({
            ...campanha('Natal'),
            fila: {
              posicao: 1,
              total: 2,
              proximas: [
                {
                  ...campanha('Ano novo'),
                  pedido_id: 'p2',
                  descricao: { frase: 'Mandar?', conserto: semPublico },
                  fila: { posicao: 2, total: 2 },
                },
              ],
            },
          });
          passouOToqueDuplo();
          doCartao(conserto.rotulo).click();
          await flushPromises();
          // Pela voz, a pergunta do botão entra na conversa depois do cartão seguinte.
          store.addUserMessage(conserto.pedido);
          await flushPromises();
          expect(doCartao(semPublico.rotulo)).toBeDefined();

          // A nova hora é da primeira campanha, e não responde a quem recebe a segunda.
          store.addUserMessage('Amanhã às 15h');
          await flushPromises();
          expect(doCartao(semPublico.rotulo)).toBeDefined();
          store.addAssistantMessage({
            content: 'Confira.',
            acao: campanha('Natal'),
            pedidoId: 'p3',
          });
          await flushPromises();
          store.addUserMessage('Melhor às 16h');
          await flushPromises();
          expect(doCartao(semPublico.rotulo)).toBeDefined();

          store.marcarAcao(store.messages.at(-2).id, 'feita', 'Agendada.');
          await flushPromises();
          expect(doCartao(semPublico.rotulo)).toBeDefined();
          store.addUserMessage('Os clientes ativos');
          store.addAssistantMessage({
            content: 'Confira.',
            acao: campanha('Ano novo'),
            pedidoId: 'p4',
          });
          await flushPromises();
          expect(doCartao(semPublico.rotulo)).toBeUndefined();
        });

        describe('disse a nova hora com outra campanha na fila', () => {
          const daFila = (title, posicao, resto = {}) => ({
            ...CAMPANHA,
            dados: { corpo: { title } },
            descricao: { frase: `${title}.` },
            fila: { posicao, total: 2 },
            ...resto,
          });
          const PASSAR = 'GUIA_VOZ.PARA_A_VOZ.PROXIMA';
          const dizerAHora = async corrigida => {
            const anoNovo = { ...daFila('Ano novo', 2), pedido_id: 'p2' };
            await tocarTarde(
              daFila('Natal', 1, {
                fila: { posicao: 1, total: 2, proximas: [anoNovo] },
              })
            );
            store.addUserMessage('Amanhã às 15h');
            await flushPromises();
            contar.mockClear();
            store.addAssistantMessage({
              content: 'Confira.',
              acao: { ...corrigida, no_lugar_de: ['p1'] },
              pedidoId: 'p3',
            });
            await flushPromises();
          };
          const passarAdiante = async () => {
            contar.mockClear();
            store.marcarAcao(store.messages.at(-1).id, 'cancelada');
            await flushPromises();
          };

          it('a corrigida chega parada: a voz não manda tocar, e "Mandar outra vez" conta só no que deu', async () => {
            await dizerAHora(daFila('Natal', 1, { fila: null, ja_foi: true }));
            const { id } = store.messages.at(-1);
            contar.mockClear();
            store.marcarAcao(id, 'executando');
            await flushPromises();
            expect(contar).not.toHaveBeenCalled();
            store.marcarAcao(id, 'feita', 'Agendada.');
            await flushPromises();
            expect(contar.mock.calls.map(([recado]) => recado)).toEqual([
              'GUIA_VOZ.PARA_A_VOZ.DEPOIS_DO_TOQUE',
            ]);
          });

          it('depois da outra só resta a parada: a voz não diz que há mais uma esperando', async () => {
            const parada = daFila('Natal', 2, { ja_foi: true });
            await dizerAHora(
              daFila('Ano novo', 1, {
                fila: {
                  posicao: 1,
                  total: 2,
                  proximas: [{ ...parada, pedido_id: 'p4' }],
                },
              })
            );
            await passarAdiante();
            expect(contar.mock.calls.map(([recado]) => recado)).toEqual([
              'GUIA_VOZ.PARA_A_VOZ.RECUSOU',
            ]);
          });

          it('a corrigida vem primeiro, sem a voz dizer que deixou como está, e depois a outra', async () => {
            await dizerAHora(
              daFila('Natal', 1, {
                fila: {
                  posicao: 1,
                  total: 2,
                  proximas: [{ ...daFila('Ano novo', 2), pedido_id: 'p2' }],
                },
              })
            );
            expect(contar.mock.calls).toEqual([
              ['GUIA_VOZ.PARA_A_VOZ.NO_PAINEL'],
            ]);
            await passarAdiante();
            expect(contar.mock.calls.map(([recado]) => recado)).toEqual([
              'GUIA_VOZ.PARA_A_VOZ.RECUSOU_E_SEGUE',
              `${PASSAR}(Ano novo.) GUIA_VOZ.PARA_A_VOZ.NO_PAINEL`,
            ]);
          });

          it('a corrigida ainda pede algo: a voz diz que o cartão é da outra, e volta a ela depois', async () => {
            const semPublico = {
              falta: 'Falta dizer quem recebe.',
              rotulo: 'Escolher quem recebe',
              pedido: 'Quero escolher quem recebe a campanha "Natal".',
            };
            await dizerAHora(
              daFila('Ano novo', 1, {
                // Com quantas pessoas, a frase do servidor não traz o nome.
                descricao: {
                  frase: 'Mandar para até 640 pessoas agora.',
                  campanha: 'Ano novo',
                },
                fila: {
                  posicao: 1,
                  total: 2,
                  proximas: [
                    {
                      ...daFila('Natal', 2),
                      descricao: { frase: 'Natal.', conserto: semPublico },
                      pedido_id: 'p4',
                    },
                  ],
                },
              })
            );
            expect(contar.mock.calls).toEqual([
              [
                `${PASSAR}(Ano novo: Mandar para até 640 pessoas agora.) GUIA_VOZ.PARA_A_VOZ.NO_PAINEL`,
              ],
            ]);
            await passarAdiante();
            expect(contar.mock.calls.at(-1)[0]).toContain(`${PASSAR}(Natal.)`);
            expect(doCartao(semPublico.rotulo)).toBeDefined();
          });
        });

        // Ela pediu a mesma campanha para outras pessoas: são duas, e a primeira continua sem resposta.
        describe('pediu a mesma campanha para outras pessoas', () => {
          const natal = (etiqueta, resto) => ({
            ...CAMPANHA,
            dados: {
              corpo: {
                title: 'Natal',
                audience: [{ type: 'Label', id: etiqueta }],
              },
            },
            ...resto,
          });
          const deFornecedores = {
            campanha: 'Natal',
            frase:
              'Mandar para até 96 pessoas com a etiqueta "fornecedores" às 15h.',
            conserto,
          };
          const APRESENTA = `GUIA_VOZ.PARA_A_VOZ.PROXIMA(Natal: ${deFornecedores.frase}) ${PERGUNTA}`;
          const semMensagem = {
            falta: 'Falta preencher uma parte da mensagem.',
            rotulo: 'Escrever a mensagem',
            pedido: 'Quero escrever a mensagem.',
          };
          const pedirParaOutros = async (acao, resto) => {
            await tocarTarde(natal(1));
            store.atualizarDescricao(
              store.messages.find(({ pedidoId }) => pedidoId === 'p1').id,
              deFornecedores
            );
            store.addUserMessage('Manda também para os clientes', {
              idDoEnvio: 'p3',
            });
            store.addAssistantMessage({
              content: 'Confira.',
              acao: natal(2, acao),
              pedidoId: 'p3',
              ...resto,
            });
            await flushPromises();
            contar.mockClear();
          };
          const ditos = () => contar.mock.calls.map(([recado]) => recado);

          it('a primeira volta atrás da nova, e a voz diz qual é antes de perguntar', async () => {
            await pedirParaOutros({
              no_lugar_de: ['p1'],
              fila: {
                posicao: 1,
                total: 2,
                proximas: [
                  natal(1, {
                    descricao: deFornecedores,
                    fila: { posicao: 2, total: 2 },
                    pedido_id: 'p4',
                  }),
                ],
              },
            });
            const { id } = store.messages.at(-1);
            store.marcarAcao(id, 'executando');
            await flushPromises();
            store.marcarAcao(id, 'feita', 'Agendada.');
            await flushPromises();
            expect(ditos()).toEqual([
              'GUIA_VOZ.PARA_A_VOZ.DEPOIS_DO_TOQUE',
              APRESENTA,
            ]);
          });

          it('a corrigida ainda pede algo, e passa na frente a de mesmo nome para outras pessoas: a voz diz qual é', async () => {
            await tocarTarde(natal(1));
            store.addUserMessage('Amanhã às 15h', { idDoEnvio: 'p3' });
            await flushPromises();
            contar.mockClear();
            store.addAssistantMessage({
              content: 'Falta a mensagem da campanha.',
              acao: natal(2, {
                descricao: {
                  campanha: 'Natal',
                  frase:
                    'Mandar para até 640 pessoas com a etiqueta "clientes".',
                },
                no_lugar_de: ['p1'],
                fila: {
                  posicao: 1,
                  total: 2,
                  proximas: [
                    natal(1, {
                      descricao: { frase: 'Mandar?', conserto: semMensagem },
                      fila: { posicao: 2, total: 2 },
                      pedido_id: 'p4',
                    }),
                  ],
                },
              }),
              pedidoId: 'p3',
            });
            await flushPromises();
            expect(ditos()).toEqual([
              'GUIA_VOZ.PARA_A_VOZ.PROXIMA(Natal: Mandar para até 640 pessoas com a etiqueta "clientes".) GUIA_VOZ.PARA_A_VOZ.NO_PAINEL',
            ]);
          });

          it('disse não à nova, que pedia algo: a voz diz qual é a primeira antes de perguntar', async () => {
            await pedirParaOutros({
              descricao: { frase: 'Mandar?', conserto: semMensagem },
            });
            store.marcarAcao(store.messages.at(-1).id, 'cancelada');
            await flushPromises();
            expect(ditos()).toEqual(['GUIA_VOZ.PARA_A_VOZ.RECUSOU', APRESENTA]);
          });

          it('respondeu ao que faltava na nova, e ela chega pronta: a voz fala dela, e não da primeira', async () => {
            await pedirParaOutros({
              descricao: { frase: 'Mandar?', conserto: semMensagem },
            });
            store.addUserMessage('Feliz Natal!', { idDoEnvio: 'p5' });
            const chave = store.abrirPendente(1, 'voz');
            await flushPromises();
            store.fecharPendente(chave);
            store.addAssistantMessage({
              content: 'Confira.',
              acao: natal(2),
              pedidoId: 'p5',
            });
            await flushPromises();
            expect(ditos()).toEqual(['GUIA_VOZ.PARA_A_VOZ.NO_PAINEL']);
          });

          it('respondeu ao que faltava na nova: com o Guia trabalhando, a voz não volta à primeira', async () => {
            await pedirParaOutros({
              descricao: { frase: 'Mandar?', conserto: semMensagem },
            });
            store.addUserMessage('Feliz Natal!', { idDoEnvio: 'p5' });
            const chave = store.abrirPendente(1, 'voz');
            await flushPromises();
            expect(ditos()).toEqual([]);

            // Fechou o painel enquanto esperava: ele volta com a pergunta.
            usePainelDoGuia().fechar();
            await flushPromises();
            expect(ditos()).toEqual([]);

            store.fecharPendente(chave);
            store.addAssistantMessage({ content: 'Pronto, anotei.' });
            await flushPromises();
            expect(usePainelDoGuia().aberto.value).toBe(true);
            expect(ditos()).toEqual([APRESENTA]);
          });
        });

        it.each([
          ['a corrigida chega antes de a antiga sair', false],
          ['a antiga sai primeiro', true],
        ])(
          'disse a nova hora com outra na fila, e %s: a voz não diz que deixou como está',
          async (_, saiAntes) => {
            const campanha = title => ({
              ...CAMPANHA,
              dados: { corpo: { title } },
            });
            await tocarTarde({
              ...campanha('Natal'),
              fila: {
                posicao: 1,
                total: 2,
                proximas: [
                  {
                    ...campanha('Ano novo'),
                    pedido_id: 'p2',
                    fila: { posicao: 2, total: 2 },
                  },
                ],
              },
            });
            const antiga = store.messages.find(({ acao }) => acao);
            store.addUserMessage('Amanhã às 15h');
            await flushPromises();
            contar.mockClear();
            const trocar = () => {
              antiga.acaoSubstituida = true;
              store.marcarAcao(antiga.id, 'cancelada');
            };
            if (saiAntes) trocar();
            store.addAssistantMessage({
              content: 'Confira.',
              acao: campanha('Natal'),
              pedidoId: 'p3',
            });
            if (!saiAntes) trocar();
            await flushPromises();
            // Um assunto por vez: primeiro a corrigida, e a próxima só depois dela.
            expect(contar.mock.calls).toEqual([
              ['GUIA_VOZ.PARA_A_VOZ.NO_PAINEL'],
            ]);
            store.marcarAcao(store.messages.at(-1).id, 'cancelada');
            await flushPromises();
            expect(contar.mock.calls.at(-1)[0]).toContain(
              'GUIA_VOZ.PARA_A_VOZ.PROXIMA'
            );
          }
        );

        const internet = async (olhar, ligada) => {
          olhar.mockReturnValue(ligada);
          window.dispatchEvent(new Event(ligada ? 'online' : 'offline'));
          await flushPromises();
        };

        it('sem internet, tocar duas vezes em "Escolher outra hora" pede uma vez só', async () => {
          await tocarTarde();
          passouOToqueDuplo();
          const olhar = vi.spyOn(navigator, 'onLine', 'get');
          await internet(olhar, false);
          doCartao(conserto.rotulo).click();
          doCartao(conserto.rotulo).click();
          await flushPromises();
          daVoz.aoAcabar('caiu');
          await internet(olhar, true);
          const pedidos = store.messages.filter(
            ({ message }) => message.content === conserto.pedido
          );
          expect(pedidos).toHaveLength(1);
          // Nem ficou outro à espera da resposta deste.
          expect(estado.guardou).toBe(false);
          olhar.mockRestore();
        });

        it.each([
          ['escreveu a nova hora', () => store.addUserMessage('Às 15h')],
          [
            'na barra, sem internet, e o pedido ainda espera a vez',
            () => {
              store.abrirPendente(1, 'outra pergunta');
              useVozDoGuia().escrever('Às 15h');
            },
          ],
        ])(
          'ela já respondeu (%s): a voz que volta não pergunta de novo',
          async (_, responde) => {
            useVozDoGuia().esquecerGuardados();
            await tocarTarde();
            passouOToqueDuplo();
            const olhar = vi.spyOn(navigator, 'onLine', 'get');
            await internet(olhar, false);
            daVoz.aoAcabar('caiu');
            await responde();
            await flushPromises();
            contar.mockClear();
            await internet(olhar, true);
            expect(estado.situacao).toBe('ligada');
            expect(contar).not.toHaveBeenCalledWith(PERGUNTA);
            useVozDoGuia().esquecerGuardados();
            olhar.mockRestore();
          }
        );

        it.each([
          ['respondeu falando', true],
          ['não respondeu', false],
        ])(
          'resolveu a hora da primeira, e a segunda pergunta quem recebe; ela %s, e a voz caiu e voltou',
          async (_, respondeu) => {
            useVozDoGuia().esquecerGuardados();
            const campanha = title => ({
              ...CAMPANHA,
              dados: { corpo: { title } },
            });
            const falta = {
              falta: 'Falta dizer quem recebe.',
              rotulo: 'Escolher quem recebe',
              pedido: 'Quero escolher quem recebe.',
            };
            const anoNovo = {
              ...campanha('Ano novo'),
              pedido_id: 'p2',
              descricao: { frase: 'Mandar?', conserto: falta },
              fila: { posicao: 2, total: 2 },
            };
            await tocarTarde({
              ...campanha('Natal'),
              fila: { posicao: 1, total: 2, proximas: [anoNovo] },
            });
            passouOToqueDuplo();
            doCartao(conserto.rotulo).click();
            await flushPromises();
            store.addUserMessage(conserto.pedido);
            store.addUserMessage('Amanhã às 15h');
            store.addAssistantMessage({
              content: 'Confira.',
              acao: campanha('Natal'),
              pedidoId: 'p3',
            });
            await flushPromises();
            store.marcarAcao(store.messages.at(-1).id, 'feita', 'Agendada.');
            await flushPromises();
            if (respondeu) store.addUserMessage('Os clientes ativos');
            await flushPromises();
            expect(doCartao(falta.rotulo)).toBeDefined();
            contar.mockClear();
            daVoz.aoAcabar('caiu');
            const olhar = vi.spyOn(navigator, 'onLine', 'get');
            await internet(olhar, false);
            await internet(olhar, true);
            expect(estado.situacao).toBe('ligada');
            const perguntas = contar.mock.calls.filter(([recado]) =>
              recado.includes('CONSERTO')
            );
            expect(perguntas).toHaveLength(respondeu ? 0 : 1);
            olhar.mockRestore();
          }
        );

        it.each([
          ['já respondeu', true, false],
          ['não respondeu', false, true],
        ])(
          'reabriu a conversa, e a voz caiu e voltou; ela %s',
          async (_, respondeu, pergunta) => {
            useVozDoGuia().esquecerGuardados();
            store.definirConversa(9);
            // Esta não chegou ao servidor, e some quando a conversa reabre.
            store.marcarNaoEnviada(store.addUserMessage('Oi, tudo bem?').id);
            await tocarTarde();
            if (respondeu) store.addUserMessage('Amanhã às 15h');
            await flushPromises();
            const proposto = store.messages.find(({ acao }) => acao);
            const turnos = store.messages
              .filter(item => item.message_type === 'user' && !item.naoEnviada)
              .map(({ message, idDoEnvio }) => ({
                pedido_id: idDoEnvio,
                pergunta: message.content,
                status: 'done',
                resposta: 'Certo.',
                acao: idDoEnvio === proposto.pedidoId ? proposto.acao : null,
              }));
            store.hidratar({ id: 9, turnos }, {});
            await flushPromises();
            expect(doCartao(conserto.rotulo)).toBeDefined();
            contar.mockClear();
            daVoz.aoAcabar('caiu');
            vi.useFakeTimers();
            const olhar = vi.spyOn(navigator, 'onLine', 'get');
            await internet(olhar, false);
            await internet(olhar, true);
            vi.useRealTimers();
            expect(estado.situacao).toBe('ligada');
            expect(contar.mock.calls.flat().includes(PERGUNTA)).toBe(pergunta);
            olhar.mockRestore();
          }
        );

        it.each([
          ['com o teclado aberto, no lugar da frase', undefined, true],
          ['ao retomar, que não traz a frase', 'Vai para 640 pessoas.', false],
        ])('para quantos vai fica à vista: %s', async (_, alcance, teclado) => {
          const largura = window.innerWidth;
          window.innerWidth = 390;
          window.dispatchEvent(new Event('resize'));
          await pedirCampanha({
            ...CAMPANHA,
            descricao: {
              frase: 'Mandar?',
              alcance,
              conserto: { ...conserto, sem_a_frase: 'Vai para 640 pessoas.' },
            },
          });
          const antesDoToque = () => naTela('[data-sem-desfazer]').textContent;
          if (teclado) {
            expect(antesDoToque()).not.toContain('640');
            naTela('[data-escrever]').click();
            await flushPromises();
          }
          expect(antesDoToque()).toContain('Vai para 640 pessoas.');
          window.innerWidth = largura;
          window.dispatchEvent(new Event('resize'));
        });

        it.each([
          ['não respondeu: pergunta uma vez', false, [[PERGUNTA]]],
          [
            'já mandou: só conta no que deu',
            true,
            [['GUIA_VOZ.PARA_A_VOZ.DEPOIS_DO_TOQUE']],
          ],
        ])('a voz caiu e voltou, e ela %s', async (_, mandou, contados) => {
          await pedirCampanha();
          const olhar = vi.spyOn(navigator, 'onLine', 'get');
          await internet(olhar, false);
          daVoz.aoAcabar('caiu');
          const { id } = store.messages.at(-1);
          store.marcarAcao(id, 'executando');
          await flushPromises();
          store.atualizarDescricao(id, { frase: 'Mandar às 10h.', conserto });
          store.marcarAcao(id, 'aguardando');
          await flushPromises();
          expect(frase()).toContain(conserto.falta);
          mockAberto.value = false;
          await flushPromises();
          mockAberto.value = true;
          await flushPromises();
          if (mandou) {
            store.marcarAcao(id, 'executando');
            await flushPromises();
            store.marcarAcao(id, 'feita', 'Começa a sair em 5 minutos.');
            await flushPromises();
          }
          contar.mockClear();
          await internet(olhar, true);
          expect(contar.mock.calls).toEqual(contados);
          olhar.mockRestore();
        });

        it('fechou o Guia, e não foi feito: a voz cita o botão que está na barra', async () => {
          await tocarTarde();
          const { id } = store.messages.findLast(({ acao }) => acao);
          store.marcarAcao(id, 'executando');
          mockAberto.value = false;
          await flushPromises();
          contar.mockClear();
          store.marcarAcao(id, 'aguardando', 'Não foi feito.');
          await flushPromises();
          expect(contar.mock.calls.map(([recado]) => recado)).toEqual([
            'GUIA_VOZ.PARA_A_VOZ.NAO_FOI(GUIA_VOZ.VER)',
          ]);
        });

        it('a voz caiu: a pergunta fica escrita na barra', async () => {
          await pedirCampanha();
          store.marcarAcao(store.messages.at(-1).id, 'executando');
          await flushPromises();
          daVoz.aoAcabar('caiu');
          await flushPromises();
          store.atualizarDescricao(store.messages.at(-1).id, {
            frase: 'Mandar às 10h.',
            conserto,
          });
          store.marcarAcao(store.messages.at(-1).id, 'aguardando');
          await flushPromises();
          expect(frase()).toContain(conserto.falta);
        });
      });

      it('ela escolheu não fazer: a voz fica sabendo e não manda tocar no botão', async () => {
        await pedirCampanha();
        contar.mockClear();
        [...document.querySelectorAll('[data-cartao-acao] button')]
          .find(el => el.textContent.includes('AUTONOMIA_GUIDE.ACTION.CANCEL'))
          .click();
        await flushPromises();
        expect(contar.mock.calls).toEqual([['GUIA_VOZ.PARA_A_VOZ.RECUSOU']]);
        expect(naTela('[data-cartao-acao]').textContent).toContain(
          'AUTONOMIA_GUIDE.ACTION.CANCELLED'
        );
        // Mudou de ideia: um toque ainda faz.
        AutonomiaGuideAPI.executarAcao
          .mockReset()
          .mockResolvedValue({ data: { mensagem: 'Disparada.' } });
        botao().click();
        await flushPromises();
        expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledTimes(1);
      });
    });

    it('depois do toque diz o que está fazendo; se não deu, oferece tentar de novo', async () => {
      let falhar;
      AutonomiaGuideAPI.executarAcao.mockReset().mockReturnValue(
        new Promise((_, erro) => {
          falhar = () => erro(RECUSOU);
        })
      );
      await conversar();
      await propor();
      await tocar('[data-pode-fazer]');
      expect(naTela('[data-frase]').textContent).toContain(
        'GUIA_VOZ.CARTAO.FAZENDO'
      );
      falhar();
      await flushPromises();
      expect(cartao()).toBeNull();
      expect(contar).toHaveBeenLastCalledWith('GUIA_VOZ.PARA_A_VOZ.NAO_DEU');
      // O motivo aparece junto da pergunta, também na fala comprida.
      const falar = async (quem, frase) => {
        daVoz.aoMudar({ fase: 'falando', quem, frase });
        await nextTick();
        return naTela('[data-frase]').textContent.trim();
      };
      const fala =
        'A mensagem para a Maria Fernanda Albuquerque não foi enviada: o canal está desligado desde ontem. Abro a tela para conectar?';
      expect(await falar('guia', fala)).toBe(fala);
      // Ela respondeu: daí em diante volta a frase de agora.
      await falar('pessoa', 'Abre, por favor.');
      expect(await falar('guia', 'Já abri a tela. Toque em Conectar.')).toBe(
        'Toque em Conectar.'
      );
    });

    // #4085 — a pessoa responde uma ação de cada vez.
    describe('com duas ações na fila', () => {
      const proporDuas = async (segunda = {}) => {
        await conversar();
        store.addUserMessage('Manda para a Rita e apaga a etiqueta');
        await nextTick();
        store.addAssistantMessage({
          content: 'São duas.',
          pedidoId: 'p1',
          acao: {
            ...MANDAR,
            fila: {
              posicao: 1,
              total: 2,
              proximas: [
                {
                  ...MANDAR,
                  pedido_id: 'p2',
                  descricao: { frase: 'Apagar a etiqueta.' },
                  fila: { posicao: 2, total: 2 },
                  ...segunda,
                },
              ],
            },
          },
        });
        await flushPromises();
        contar.mockClear();
        AutonomiaGuideAPI.executarAcao.mockReset();
        AutonomiaGuideAPI.recusarAcao.mockClear();
      };
      const falar = async frase => {
        daVoz.aoMudar({ fase: 'ouvindo', quem: 'pessoa', frase });
        await nextTick();
      };
      const emDestaque = () =>
        naTela('[data-pode-fazer]').classList.contains('ring-4');
      const PROXIMA =
        'GUIA_VOZ.PARA_A_VOZ.PROXIMA(Apagar a etiqueta.) GUIA_VOZ.PARA_A_VOZ.CARTAO';

      it('o "sim" falado no primeiro não confirma nem destaca o segundo', async () => {
        await proporDuas();
        await falar('sim');
        expect(emDestaque()).toBe(true);
        expect(AutonomiaGuideAPI.executarAcao).not.toHaveBeenCalled();

        AutonomiaGuideAPI.executarAcao.mockResolvedValue({
          data: { mensagem: 'Mandada.' },
        });
        await tocar('[data-pode-fazer]');
        expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledTimes(1);
        expect(cartao().textContent).toContain('Apagar a etiqueta.');
        expect(emDestaque()).toBe(false);
        // A mesma fala, que ainda não tinha acabado.
        await falar('sim, pode mandar');
        expect(emDestaque()).toBe(false);
        expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledTimes(1);

        // Agora ela fala deste.
        daVoz.aoMudar({
          fase: 'falando',
          quem: 'guia',
          frase: 'E a etiqueta?',
        });
        await nextTick();
        await falar('sim');
        expect(emDestaque()).toBe(true);
        expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledTimes(1);
      });

      it('o "sim" do primeiro que só chega depois do toque não destaca o segundo', async () => {
        await proporDuas();
        daVoz.aoMudar({ fase: 'ouvindo', quem: 'guia', frase: 'Mando?' });
        AutonomiaGuideAPI.executarAcao.mockResolvedValue({
          data: { mensagem: 'Mandada.' },
        });
        await tocar('[data-pode-fazer]');
        await falar('sim');
        expect(cartao().textContent).toContain('Apagar a etiqueta.');
        expect(emDestaque()).toBe(false);
      });

      it('conta no que deu a primeira e diz do que é a segunda', async () => {
        await proporDuas();
        AutonomiaGuideAPI.executarAcao.mockResolvedValue({
          data: { mensagem: 'Mandada.' },
        });
        await tocar('[data-pode-fazer]');
        expect(contar.mock.calls.map(([recado]) => recado)).toEqual([
          'GUIA_VOZ.PARA_A_VOZ.DEPOIS_DO_TOQUE',
          PROXIMA,
        ]);
      });

      it('a segunda chega com a voz caída: na volta, a voz diz do que ela é', async () => {
        await proporDuas();
        const olhar = vi.spyOn(navigator, 'onLine', 'get');
        olhar.mockReturnValue(false);
        window.dispatchEvent(new Event('offline'));
        daVoz.aoAcabar('caiu');
        AutonomiaGuideAPI.executarAcao.mockResolvedValue({
          data: { mensagem: 'Mandada.' },
        });
        await tocar('[data-pode-fazer]');
        olhar.mockRestore();
        window.dispatchEvent(new Event('online'));
        await flushPromises();
        expect(contar.mock.calls.map(([recado]) => recado)).toContain(PROXIMA);
      });

      it('não deu: conta sem perguntar se tenta de novo', async () => {
        await proporDuas();
        AutonomiaGuideAPI.executarAcao.mockRejectedValue(RECUSOU);
        await tocar('[data-pode-fazer]');
        expect(contar.mock.calls.map(([recado]) => recado)).toEqual([
          'GUIA_VOZ.PARA_A_VOZ.NAO_DEU_E_SEGUE',
          PROXIMA,
        ]);
      });

      it('quem não ouviu lê no que deu a primeira', async () => {
        await proporDuas();
        AutonomiaGuideAPI.executarAcao.mockRejectedValue(RECUSOU);
        await tocar('[data-pode-fazer]');
        const frase = () => naTela('[data-frase]').textContent.trim();
        const fala = 'Não consegui mandar. Agora, a etiqueta.';
        daVoz.aoMudar({ fase: 'falando', quem: 'guia', frase: fala });
        await nextTick();
        expect(frase()).toBe(fala);
        daVoz.aoMudar({ fase: 'ouvindo', quem: 'guia', frase: fala });
        await nextTick();
        expect(frase()).toBe('GUIA_VOZ.CARTAO.ANTERIOR.FALHOU');
      });

      it('com o painel aberto, o cartão fica só lá, e a voz fala do botão certo', async () => {
        await proporDuas();
        AutonomiaGuideAPI.executarAcao.mockRejectedValue(RECUSOU);
        await tocar('[data-pode-fazer]');
        expect(cartao()).not.toBeNull();
        daVoz.aoMudar({ fase: 'ouvindo', quem: 'guia', frase: 'E esta?' });

        mockAberto.value = true;
        await flushPromises();
        expect(cartao()).toBeNull();
        expect(naTela('[data-cartao-acao]')).not.toBeNull();
        expect(contar).toHaveBeenLastCalledWith(
          'GUIA_VOZ.PARA_A_VOZ.NO_PAINEL'
        );
        // O que houve com a primeira continua dito.
        expect(naTela('[data-frase]').textContent).toContain(
          'GUIA_VOZ.CARTAO.ANTERIOR.FALHOU'
        );

        mockAberto.value = false;
        await flushPromises();
        expect(cartao()).not.toBeNull();
        expect(contar).toHaveBeenLastCalledWith('GUIA_VOZ.PARA_A_VOZ.CARTAO');
      });

      it('na tela que traz a conversa embutida, o painel não aparece, e o cartão fica na barra', async () => {
        await proporDuas();
        falso.rota.meta = { guiaEmbutido: true };
        mockAberto.value = true;
        await flushPromises();
        expect(cartao()).not.toBeNull();
      });

      it('respondeu todas: a voz volta à que não deu, com o motivo', async () => {
        await proporDuas();
        AutonomiaGuideAPI.executarAcao.mockRejectedValueOnce(RECUSOU);
        await tocar('[data-pode-fazer]');
        contar.mockClear();
        // O toque logo depois de o segundo cartão entrar não vale.
        const depois = Date.now() + 1000;
        vi.spyOn(Date, 'now').mockReturnValue(depois);
        AutonomiaGuideAPI.executarAcao.mockResolvedValue({
          data: { mensagem: 'Apagada.' },
        });
        await tocar('[data-pode-fazer]');
        expect(contar.mock.calls.map(([recado]) => recado)).toEqual([
          'GUIA_VOZ.PARA_A_VOZ.DEPOIS_DO_TOQUE GUIA_VOZ.PARA_A_VOZ.FALTOU(Mandar? (O canal está desligado.))',
        ]);
        Date.now.mockRestore();
        // Quem não ouviu lê também no que deu a última.
        const fala =
          'Apaguei. A mensagem não foi: canal desligado. Abro a tela para conectar?';
        daVoz.aoMudar({ fase: 'falando', quem: 'guia', frase: fala });
        await nextTick();
        expect(naTela('[data-frase]').textContent.trim()).toBe(fala);
      });

      it('ninguém sabe se foi: conta sem perguntar se abre a tela', async () => {
        await proporDuas();
        AutonomiaGuideAPI.executarAcao.mockRejectedValue({
          response: { status: 409, data: { acao_estado: 'sem_certeza' } },
        });
        await tocar('[data-pode-fazer]');
        expect(contar.mock.calls.map(([recado]) => recado)).toEqual([
          'GUIA_VOZ.PARA_A_VOZ.SEM_CERTEZA_E_SEGUE',
          PROXIMA,
        ]);
      });

      it('o "não" fica guardado no servidor e passa para a segunda', async () => {
        await proporDuas();
        await tocar('[data-agora-nao]');
        expect(AutonomiaGuideAPI.recusarAcao.mock.calls).toEqual([['p1']]);
        expect(contar.mock.calls.map(([recado]) => recado)).toEqual([
          'GUIA_VOZ.PARA_A_VOZ.RECUSOU_E_SEGUE',
          PROXIMA,
        ]);
        expect(cartao().textContent).toContain('Apagar a etiqueta.');
      });

      it('disse "não" ao que já tinha feito em outra aba: a voz conta que foi feito', async () => {
        await proporDuas();
        AutonomiaGuideAPI.recusarAcao.mockResolvedValueOnce({
          data: { acao_estado: 'feita', mensagem: 'Mensagem enviada.' },
        });
        await tocar('[data-agora-nao]');
        await flushPromises();
        expect(contar.mock.calls.map(([recado]) => recado)).toContain(
          'GUIA_VOZ.PARA_A_VOZ.DEPOIS_DO_TOQUE'
        );
      });

      it('a segunda é uma campanha: o painel abre, e a apresentação sai uma vez só', async () => {
        await proporDuas({ nome: 'POST campaigns/:id/resume' });
        expect(naTela('[data-guia-painel]')).toBeNull();
        await tocar('[data-agora-nao]');
        expect(cartao()).toBeNull();
        expect(naTela('[data-guia-painel]')).not.toBeNull();
        expect(contar).toHaveBeenLastCalledWith(
          'GUIA_VOZ.PARA_A_VOZ.PROXIMA(Apagar a etiqueta.) GUIA_VOZ.PARA_A_VOZ.NO_PAINEL'
        );
        mockAberto.value = false;
        await flushPromises();
        expect(contar).toHaveBeenLastCalledWith(
          'GUIA_VOZ.PARA_A_VOZ.FECHOU_O_PAINEL'
        );
      });
    });

    it('ninguém sabe se foi: não oferece de novo, oferece abrir para ver', async () => {
      AutonomiaGuideAPI.executarAcao.mockReset().mockRejectedValue({
        response: { status: 409, data: { acao_estado: 'sem_certeza' } },
      });
      await conversar();
      await propor();
      await tocar('[data-pode-fazer]');
      expect(cartao()).toBeNull();
      expect(contar).toHaveBeenLastCalledWith(
        'GUIA_VOZ.PARA_A_VOZ.SEM_CERTEZA'
      );
      const fala = 'Não deu para confirmar. Quer que eu abra a tela?';
      daVoz.aoMudar({ fase: 'falando', quem: 'guia', frase: fala });
      await nextTick();
      expect(naTela('[data-frase]').textContent.trim()).toBe(fala);
    });

    it('com certeza não foi: o cartão fica, e a voz aponta o botão dele', async () => {
      AutonomiaGuideAPI.executarAcao.mockReset().mockRejectedValue({
        response: {
          status: 409,
          data: { acao_estado: 'nao_feita', error: 'Não foi feito.' },
        },
      });
      await conversar();
      await propor();
      await tocar('[data-pode-fazer]');
      expect(cartao()).not.toBeNull();
      expect(contar).toHaveBeenLastCalledWith(
        'GUIA_VOZ.PARA_A_VOZ.NAO_FOI(GUIA_VOZ.CARTAO.PODE_FAZER)'
      );
    });

    it('sem resposta do servidor, diz que está conferindo', async () => {
      AutonomiaGuideAPI.executarAcao
        .mockReset()
        .mockRejectedValue(new Error('caiu'));
      await conversar();
      store.addUserMessage('Manda para a Rita');
      await nextTick();
      store.addAssistantMessage({
        content: 'Confira.',
        acao: MANDAR,
        pedidoId: 'pedido-1',
      });
      await nextTick();
      await tocar('[data-pode-fazer]');
      expect(naTela('[data-frase]').textContent).toContain(
        'GUIA_VOZ.CARTAO.CONFERINDO'
      );
      daVoz.aoMudar({
        fase: 'falando',
        quem: 'guia',
        frase: 'O funil tem quatro etapas.',
      });
      await nextTick();
      expect(naTela('[data-frase]').textContent).toContain('quatro etapas');
      daVoz.aoMudar({ fase: 'ouvindo' });
      await nextTick();
      expect(naTela('[data-frase]').textContent).toContain('quatro etapas');
    });

    it('sem internet depois do toque, o que ela escreve aparece como guardado', async () => {
      AutonomiaGuideAPI.executarAcao
        .mockReset()
        .mockReturnValue(new Promise(() => {}));
      await conversar();
      await propor();
      await tocar('[data-pode-fazer]');
      falso.ligarVoz.mockRejectedValue(new Error('caiu'));
      vi.spyOn(navigator, 'onLine', 'get').mockReturnValue(false);
      window.dispatchEvent(new Event('offline'));
      daVoz.aoAcabar('caiu');
      await nextTick();
      const frase = () => naTela('[data-frase]').textContent;
      expect(frase()).toContain('GUIA_VOZ.CARTAO.CONFIRO_QUANDO_VOLTAR');

      const campo = naTela('[data-barra-da-voz] input');
      campo.value = 'E avisa o Pedro';
      campo.dispatchEvent(new Event('input'));
      campo.form.dispatchEvent(new Event('submit', { cancelable: true }));
      await flushPromises();
      expect(frase()).toContain('GUIA_VOZ.GUARDEI');
      vi.restoreAllMocks();
      window.dispatchEvent(new Event('online'));
    });

    it.each([
      [
        'com motivo, oferece resolver',
        RECUSOU,
        'NAO_DEU O canal está desligado. GUIA_VOZ.AJUDO_A_RESOLVER',
      ],
      [
        'sem motivo, oferece tentar de novo',
        { response: { status: 422 } },
        'TENTAR_DE_NOVO',
      ],
    ])('não deu com a voz caída: %s', async (_, erro, oferta) => {
      AutonomiaGuideAPI.executarAcao.mockReset().mockRejectedValue(erro);
      await conversar();
      await propor();
      falso.ligarVoz.mockRejectedValue(new Error('caiu'));
      daVoz.aoAcabar('caiu');
      await nextTick();
      await tocar('[data-pode-fazer]');
      expect(naTela('[data-frase]').textContent).toContain(
        `GUIA_VOZ.${oferta}`
      );
    });

    it('o que não tem volta vem antes dos detalhes', async () => {
      await conversar();
      store.addUserMessage('Dispara a campanha');
      await nextTick();
      store.addAssistantMessage({
        content: 'Confira.',
        acao: {
          ...MANDAR,
          descricao: {
            frase: 'Disparar?',
            detalhe: 'Quando',
            aviso: 'Sem volta',
          },
        },
      });
      await nextTick();
      const texto = cartao().textContent;
      expect(texto.indexOf('Sem volta')).toBeLessThan(texto.indexOf('Quando'));
    });

    it('o da conversa guardada, que abriu depois do toque, fica no painel', async () => {
      await conversar();
      store.hidratar({
        id: 9,
        turnos: [
          {
            pedido_id: 'p',
            pergunta: 'Manda para a Rita',
            status: 'done',
            resposta: 'Confira.',
            acao: MANDAR,
          },
        ],
      });
      await nextTick();
      expect(cartao()).toBeNull();
    });

    it('conversar de novo na despedida não traz o de antes', async () => {
      await conversar();
      responder();
      daVoz.perguntar('Manda para a Rita', vi.fn());
      await flushPromises();
      await propor();
      expect(cartao()).not.toBeNull();
      useVozDoGuia().encerrar();
      await nextTick();
      expect(estado.situacao).toBe('fim');
      await useVozDoGuia().conversar();
      await flushPromises();
      expect(estado.situacao).toBe('ligada');
      expect(cartao()).toBeNull();
    });
  });

  it('com uma conversa embutida na tela, o recado e o cursor ficam no painel', async () => {
    falso.pedirMicrofone.mockRejectedValue(new Error('negado'));
    montar(GuiaNaTela);
    montar(VozNaTela);
    const embutida = montar(AutonomiaGuideContainer, {
      props: { embutido: true },
    });
    await flushPromises();
    await tocar('[data-conversar]');
    await quadro();
    expect(embutida.element.contains(document.activeElement)).toBe(false);
    expect(naTela('[data-guia-painel]').contains(document.activeElement)).toBe(
      true
    );
  });

  it('na tela que já traz a conversa, o recado e o cursor ficam nela', async () => {
    falso.rota.meta = { guiaEmbutido: true };
    const embutida = montar(AutonomiaGuideContainer, {
      props: { embutido: true },
    });
    falso.pedirMicrofone.mockRejectedValue(new Error('negado'));
    montar(VozNaTela);
    await useVozDoGuia().conversar();
    await flushPromises();
    const recado = naTela('[data-microfone-desligado]');
    expect(embutida.element.contains(recado)).toBe(true);
    expect(embutida.element.contains(document.activeElement)).toBe(true);
  });

  it('ligação tocando não muda nada; atendida, a voz fica em pausa', async () => {
    await conversar();
    const { calls } = useCallsStore();
    calls.push({ callSid: 'a', isActive: false });
    await nextTick();
    expect(estado.situacao).toBe('ligada');
    calls[0].isActive = true;
    await nextTick();
    expect(estado.situacao).toBe('pausa');
  });

  it('com ligação na tela, o cartão da voz dá lugar a ela e volta depois', async () => {
    await conversar();
    store.addUserMessage('Manda para a Rita');
    await nextTick();
    store.addAssistantMessage({
      content: 'Confira.',
      acao: { nome: 'x', dados: {}, descricao: { frase: 'Mandar?' } },
    });
    await nextTick();
    const cartao = () => naTela('[data-cartao-da-voz]');
    const frase = () => naTela('[data-frase]').textContent;
    expect(cartao()).not.toBeNull();

    const chamadas = useCallsStore();
    chamadas.calls.push({ callSid: 'a', isActive: false });
    await nextTick();
    expect(cartao()).toBeNull();
    expect(frase()).toContain('GUIA_VOZ.DEPOIS_DA_LIGACAO');
    expect(contar).toHaveBeenLastCalledWith(
      'GUIA_VOZ.PARA_A_VOZ.CHEGOU_LIGACAO'
    );
    expect(naTela('[data-escrever]')).toBeNull();
    // "Encerrar" aqui pareceria desligar o telefone.
    expect(naTela('[data-encerrar]')).toBeNull();
    expect(naTela('[data-parar-de-ouvir]')).not.toBeNull();
    chamadas.calls[0].isActive = true;
    await nextTick();
    expect(cartao()).toBeNull();
    expect(frase()).toContain('GUIA_VOZ.DEPOIS_DA_LIGACAO');
    // Um toque aqui faria o Guia ouvir o cliente.
    expect(naTela('[data-voltar-a-falar]')).toBeNull();
    expect(naTela('[data-encerrar]')).toBeNull();

    chamadas.calls = [];
    await nextTick();
    expect(cartao()).not.toBeNull();
    // Em pausa ninguém ouve: não diz "é só falar".
    expect(frase()).toContain('GUIA_VOZ.TOQUE_PARA_VOLTAR');
    expect(naTela('[data-voltar-a-falar]')).not.toBeNull();

    // Ela toca em pausa, e a barra diz no que deu.
    passouOToqueDuplo();
    AutonomiaGuideAPI.executarAcao
      .mockReset()
      .mockResolvedValue({ data: { mensagem: 'Mensagem enviada.' } });
    await tocar('[data-pode-fazer]');
    expect(cartao()).toBeNull();
    expect(frase()).toContain('Mensagem enviada.');
  });

  it('a ligação que acaba sem ela atender devolve o cartão, e a voz volta a citar o botão', async () => {
    await conversar();
    store.addUserMessage('Manda para a Rita');
    await nextTick();
    store.addAssistantMessage({
      content: 'Confira.',
      acao: { nome: 'x', dados: {}, descricao: { frase: 'Mandar?' } },
    });
    await nextTick();
    const chamadas = useCallsStore();
    chamadas.calls.push({ callSid: 'a', isActive: false });
    await nextTick();
    chamadas.calls = [];
    await nextTick();
    expect(estado.situacao).toBe('ligada');
    expect(contar).toHaveBeenLastCalledWith('GUIA_VOZ.PARA_A_VOZ.CARTAO');
  });

  const proporParaRita = async () => {
    await conversar();
    store.addUserMessage('Manda para a Rita');
    await nextTick();
    store.addAssistantMessage({
      content: 'Confira.',
      acao: { nome: 'x', dados: {}, descricao: { frase: 'Mandar?' } },
    });
    await nextTick();
  };

  it('o aviso de "Ligação perdida" na tela: o pedido só volta depois que ela o fecha', async () => {
    await proporParaRita();
    const ligacoes = useLigacoesWahaStore();
    ligacoes.tocou({ id: 1, caller: { name: 'Pedro' } });
    await nextTick();
    ligacoes.terminou({ id: 1, end_reason: 'ringing_timeout' });
    await nextTick();
    expect(ligacoes.ligacoes[0].estado).toBe('perdida');
    expect(naTela('[data-cartao-da-voz]')).toBeNull();
    expect(naTela('[data-frase]').textContent).toContain(
      'GUIA_VOZ.FECHE_O_AVISO'
    );
    // A ligação acabou: os botões da barra já voltaram.
    expect(naTela('[data-encerrar]')).not.toBeNull();
    expect(contar).toHaveBeenLastCalledWith(
      'GUIA_VOZ.PARA_A_VOZ.CHEGOU_LIGACAO'
    );
    ligacoes.remover(1);
    await nextTick();
    expect(naTela('[data-cartao-da-voz]')).not.toBeNull();
    expect(contar).toHaveBeenLastCalledWith('GUIA_VOZ.PARA_A_VOZ.CARTAO');

    // O segundo toque em "Fechar" cai em cima do "Mandar" ou do "Agora não": nada acontece, e o pedido continua lá.
    AutonomiaGuideAPI.executarAcao
      .mockReset()
      .mockResolvedValue({ data: { mensagem: 'Mensagem enviada.' } });
    await tocar('[data-pode-fazer]');
    await tocar('[data-agora-nao]');
    expect(AutonomiaGuideAPI.executarAcao).not.toHaveBeenCalled();
    expect(naTela('[data-cartao-da-voz]')).not.toBeNull();
    passouOToqueDuplo();
    await tocar('[data-pode-fazer]');
    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledTimes(1);
  });

  it('a campanha que chega durante a ligação abre o painel só depois dela', async () => {
    await conversar();
    store.addUserMessage('Dispara a campanha');
    await nextTick();
    const chamadas = useCallsStore();
    chamadas.calls.push({ callSid: 'a', isActive: true });
    await nextTick();
    store.addAssistantMessage({
      content: 'Confira.',
      acao: {
        nome: 'POST campaigns/:id/resume',
        dados: {},
        descricao: { frase: 'Disparar?' },
      },
    });
    await flushPromises();
    expect(naTela('[data-guia-painel]')).toBeNull();
    expect(naTela('[data-frase]').textContent).toContain(
      'GUIA_VOZ.DEPOIS_DA_LIGACAO'
    );
    vi.useFakeTimers();
    chamadas.calls = [];
    await nextTick();
    // Outra ligação chega logo em seguida: o painel continua esperando.
    chamadas.calls = [{ callSid: 'b', isActive: true }];
    await vi.advanceTimersByTimeAsync(600);
    expect(naTela('[data-guia-painel]')).toBeNull();
    chamadas.calls = [];
    await nextTick();
    // E mais uma, que toca e sai na hora: os 600 ms contam da última.
    await vi.advanceTimersByTimeAsync(300);
    chamadas.calls = [{ callSid: 'c', isActive: true }];
    await nextTick();
    chamadas.calls = [];
    await nextTick();
    await vi.advanceTimersByTimeAsync(400);
    expect(naTela('[data-guia-painel]')).toBeNull();
    await vi.advanceTimersByTimeAsync(200);
    vi.useRealTimers();
    await flushPromises();
    expect(naTela('[data-guia-painel]')).not.toBeNull();
  });

  it('vai atender no celular: o Guia não ouve a conversa ao lado', async () => {
    await conversar();
    emitter.emit(BUS_EVENTS.VAI_ATENDER_NO_CELULAR);
    await nextTick();
    expect(estado.situacao).toBe('pausa');
  });

  it('a voz caiu e voltou: a nova fica sabendo do cartão que esperava', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    await proporParaRita();
    contar.mockClear();
    daVoz.aoAcabar('caiu');
    await nextTick();
    expect(estado.situacao).toBe('caiu');
    await vi.advanceTimersByTimeAsync(1500);
    expect(estado.situacao).toBe('ligada');
    expect(contar.mock.calls).toEqual([['GUIA_VOZ.PARA_A_VOZ.CARTAO']]);
    vi.useRealTimers();
  });

  it('parou de ouvir com o telefone tocando: o pedido continua guardado e volta', async () => {
    await conversar();
    store.addUserMessage('Manda para a Rita');
    await nextTick();
    store.addAssistantMessage({
      content: 'Confira.',
      acao: { nome: 'x', dados: {}, descricao: { frase: 'Mandar?' } },
    });
    await nextTick();
    const chamadas = useCallsStore();
    chamadas.calls.push({ callSid: 'a', isActive: false });
    await nextTick();
    await tocar('[data-parar-de-ouvir]');
    expect(estado.situacao).toBe('pausa');
    expect(naTela('[data-voltar-a-falar]')).toBeNull();
    expect(naTela('[data-parar-de-ouvir]')).toBeNull();
    expect(naTela('[data-frase]').textContent).toContain(
      'GUIA_VOZ.DEPOIS_DA_LIGACAO'
    );

    chamadas.calls = [];
    await nextTick();
    expect(naTela('[data-cartao-da-voz]')).not.toBeNull();
    expect(naTela('[data-voltar-a-falar]')).not.toBeNull();
  });

  it('voltou da ligação: a voz nova fica sabendo do cartão que esperava', async () => {
    await conversar();
    store.addUserMessage('Manda para a Rita');
    await nextTick();
    store.addAssistantMessage({
      content: 'Confira.',
      acao: { nome: 'x', dados: {}, descricao: { frase: 'Mandar?' } },
    });
    await nextTick();
    const chamadas = useCallsStore();
    chamadas.calls.push({ callSid: 'a', isActive: true });
    await nextTick();
    chamadas.calls = [];
    await nextTick();
    await tocar('[data-voltar-a-falar]');
    expect(estado.situacao).toBe('ligada');
    expect(contar.mock.calls).toEqual([['GUIA_VOZ.PARA_A_VOZ.CARTAO']]);
  });

  it('numa ligação, o painel não oferece conversar', async () => {
    montar(GuiaNaTela);
    montar(VozNaTela);
    await flushPromises();
    expect(naTela('[data-conversar]')).not.toBeNull();
    useCallsStore().calls.push({ callSid: 'a', isActive: true });
    await nextTick();
    expect(naTela('[data-conversar]')).toBeNull();
  });

  it('atendeu sem pedido esperando: a barra só diz que parou de ouvir', async () => {
    await conversar();
    useCallsStore().calls.push({ callSid: 'a', isActive: true });
    await nextTick();
    expect(naTela('[data-frase]').textContent).toContain(
      'GUIA_VOZ.PAREI_DE_OUVIR'
    );
  });

  it('duas ligações numa tela baixa: a barra calada dá lugar aos cartões e volta depois', async () => {
    const daLugar = () =>
      naTela('[data-barra-da-voz]').className.includes('45rem)]:hidden');
    await conversar();
    const chamadas = useCallsStore();
    chamadas.calls.push({ callSid: 'a', isActive: true });
    await nextTick();
    expect(daLugar()).toBe(false);
    useLigacoesWahaStore().tocou({ id: 1, caller: { name: 'Pedro' } });
    await nextTick();
    expect(daLugar()).toBe(true);
    chamadas.calls = [];
    await nextTick();
    expect(daLugar()).toBe(false);
  });

  it('duas ligações tocando: ele para de ouvir antes de ela atender, e a barra dá lugar', async () => {
    await conversar();
    useLigacoesWahaStore().tocou({ id: 1, caller: { name: 'Pedro' } });
    await nextTick();
    expect(estado.situacao).toBe('ligada');
    useCallsStore().calls.push({ callSid: 'a', isActive: false });
    await nextTick();
    expect(estado.situacao).toBe('pausa');
    expect(naTela('[data-barra-da-voz]').className).toContain('45rem)]:hidden');
  });

  it('a resposta que chega com a voz em pausa aparece na barra', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    await conversar();
    const text = 'São 12 conversas. Quatro são de hoje.';
    responder({ text });
    daVoz.perguntar('Quantas conversas?', vi.fn());
    useCallsStore().calls.push({ callSid: 'a', isActive: true });
    await nextTick();
    expect(estado.situacao).toBe('pausa');
    await vi.advanceTimersByTimeAsync(6000);
    expect(naTela('[data-frase]').textContent).toContain(text);
    vi.useRealTimers();
  });

  it('sem a barra na tela, a voz desliga', async () => {
    await conversar();
    montados.pop().unmount();
    expect(estado.situacao).toBe('desligada');
  });
});
