import { h, nextTick, reactive, ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import SidePanel from 'dashboard/components-next/side-panel/SidePanel.vue';
import { useJanelaAberta } from 'dashboard/composables/useJanelaAberta';
import LigacaoNaFrente from '../LigacaoNaFrente.vue';

// #4168 — quem está com uma gaveta ou janela aberta acha "Atender", e tocar nele
// não fecha nem apaga o que a pessoa escrevia.
const mocks = vi.hoisted(() => ({
  chamadas: null,
  waha: null,
  wahaNaConversa: false,
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: chave => chave }) }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref(false),
}));
vi.mock('dashboard/stores/calls', () => ({
  useCallsStore: () => mocks.chamadas,
}));
vi.mock('dashboard/stores/ligacoesWaha', () => ({
  useLigacoesWahaStore: () => mocks.waha,
}));
vi.mock('../FloatingCallWidget.vue', () => ({
  __esModule: true,
  default: { template: '<button data-atender>Atender</button>' },
}));
vi.mock('../waha/JanelaDaLigacaoWaha.vue', () => ({
  default: {
    // Na conversa aberta, depois que a agente de IA atende, não há cartão nesta camada.
    render: () => h('div', mocks.wahaNaConversa && { 'data-sem-cartao': '' }),
  },
}));

const global = { mocks: { $t: chave => chave } };
const naTela = seletor => document.querySelector(seletor);
const quadro = async () => {
  await new Promise(resolve => {
    requestAnimationFrame(() => requestAnimationFrame(resolve));
  });
  await flushPromises();
};
const tocar = async el => {
  ['pointerdown', 'mousedown', 'mouseup', 'pointerup', 'click'].forEach(tipo =>
    el.dispatchEvent(new MouseEvent(tipo, { bubbles: true, composed: true }))
  );
  await quadro();
};

describe('LigacaoNaFrente', () => {
  let abertos;
  const montar = (componente, opcoes = {}) => {
    const wrapper = mount(componente, {
      attachTo: document.body,
      global,
      ...opcoes,
    });
    abertos.push(wrapper);
    return wrapper;
  };
  const janela = () =>
    montar(Dialog, { slots: { default: () => h('input', { id: 'nome' }) } });

  beforeEach(async () => {
    abertos = [];
    Element.prototype.getClientRects = () => [{}];
    HTMLDialogElement.prototype.showModal = function abrir() {
      this.setAttribute('open', '');
    };
    HTMLDialogElement.prototype.close = function fechar() {
      this.removeAttribute('open');
    };
    window.ResizeObserver = class {
      constructor(aoMedir) {
        this.aoMedir = aoMedir;
      }

      observe(elemento) {
        const altura = elemento.dataset?.semCartao === undefined ? 100 : 0;
        this.aoMedir([
          {
            contentRect: { width: 400, height: altura },
            contentBoxSize: [{ inlineSize: 400, blockSize: altura }],
          },
        ]);
      }

      disconnect() {
        this.aoMedir = null;
      }
    };
    mocks.chamadas = reactive({ hasActiveCall: false, hasIncomingCall: true });
    mocks.waha = reactive({ ligacoes: [] });
    montar(LigacaoNaFrente);
    await flushPromises();
  });
  afterEach(() => {
    abertos.reverse().forEach(wrapper => wrapper.unmount());
    document.body.innerHTML = '';
  });
  afterAll(() => {
    delete Element.prototype.getClientRects;
    delete window.ResizeObserver;
  });

  it('fica numa camada acima das gavetas e das janelas do painel', () => {
    expect(naTela('[data-ligacao-na-frente]').classList).toContain('z-[10002]');
  });

  it('entra na janela nativa e volta para a página quando ela fecha', async () => {
    const dialogo = janela();
    dialogo.vm.open();
    await quadro();
    expect(naTela('[data-atender]').closest('dialog')).not.toBeNull();

    dialogo.vm.close();
    await quadro();
    expect(naTela('[data-atender]').closest('dialog')).toBeNull();
  });

  it('continua na tela quando a janela some da página com ela dentro', async () => {
    const dialogo = janela();
    dialogo.vm.open();
    await quadro();

    dialogo.unmount();
    abertos.pop();
    await quadro();
    expect(naTela('[data-atender]')).not.toBeNull();
  });

  it('com duas janelas, entra na que foi aberta por último', async () => {
    const primeira = janela();
    const segunda = janela();
    segunda.vm.open();
    await quadro();
    primeira.vm.open();
    await quadro();

    const [daPrimeira] = document.querySelectorAll('dialog');
    expect(naTela('[data-atender]').closest('dialog')).toBe(daPrimeira);
  });

  it('com duas já abertas quando a ligação chega, entra na de cima', async () => {
    mocks.chamadas.hasIncomingCall = false;
    const primeira = janela();
    const segunda = janela();
    segunda.vm.open();
    primeira.vm.open();
    await quadro();
    const [daPrimeira] = document.querySelectorAll('dialog');
    document.elementFromPoint = () => daPrimeira;

    mocks.chamadas.hasIncomingCall = true;
    await quadro();
    expect(naTela('[data-atender]').closest('dialog')).toBe(daPrimeira);
    delete document.elementFromPoint;
  });

  it.each([
    ['no celular, o teclado desce quando toca, e o texto fica', true],
    ['no computador, quem escreve continua no campo', false],
  ])('%s', async (_, deToque) => {
    const matchMedia = window.matchMedia;
    window.matchMedia = () => ({ matches: deToque });
    mocks.chamadas.hasIncomingCall = false;
    const salvar = vi.fn();
    const gaveta = document.createElement('div');
    gaveta.setAttribute('aria-modal', 'true');
    const campo = document.createElement('textarea');
    campo.value = 'meio escrito';
    campo.addEventListener('blur', salvar);
    gaveta.append(campo);
    document.body.append(gaveta);
    await quadro();
    campo.focus();

    mocks.chamadas.hasIncomingCall = true;
    await quadro();
    expect(document.activeElement === campo).toBe(!deToque);
    expect(campo.value).toBe('meio escrito');
    // Há campo que salva ao perder o foco: o texto pela metade não pode ir.
    expect(salvar).not.toHaveBeenCalled();
    window.matchMedia = matchMedia;
  });

  it('com uma ligação de cada tipo, um cartão dá lugar ao outro', async () => {
    const espaco = (nome = '--outra-ligacao') =>
      naTela('[data-ligacao-na-frente]').style.getPropertyValue(nome);
    mocks.chamadas.hasIncomingCall = false;
    await quadro();
    expect(espaco()).toBe('0px');
    expect(espaco('--piso')).toBe('0.5rem');

    mocks.chamadas.hasIncomingCall = true;
    await quadro();
    expect(espaco()).toBe('112px');

    expect(naTela('[data-ligacao-na-frente]').dataset.duas).toBe('');
    // As alturas dos dois: cada um sobe ou desce só até onde os dois cabem.
    expect(espaco('--cartao-waha')).toBe('100px');
    expect(espaco('--as-duas')).toBe('224px');
    expect(espaco('--piso')).toContain('112px - 2rem');
  });

  it('sem o cartão do QR Code nesta camada, o outro fica como se estivesse sozinho', async () => {
    abertos.pop().unmount();
    mocks.wahaNaConversa = true;
    mocks.waha.ligacoes = [{ id: 1, estado: 'em_ligacao' }];
    montar(LigacaoNaFrente);
    await quadro();
    mocks.wahaNaConversa = false;

    const camada = naTela('[data-ligacao-na-frente]');
    expect(camada.dataset.duas).toBeUndefined();
    expect(camada.style.getPropertyValue('--as-duas')).toBe('0px');
  });

  it('a janela antiga fica no meio da tela; a gaveta, não', async () => {
    const { noMeio } = useJanelaAberta();
    const antiga = document.createElement('div');
    antiga.className = 'modal-mask right-aligned';
    document.body.append(antiga);
    await quadro();
    expect(noMeio.value).toBe(false);

    antiga.remove();
    antiga.className = 'modal-mask';
    document.body.append(antiga);
    await quadro();
    expect(noMeio.value).toBe(true);
  });

  it('tocar no cartão não fecha a janela; tocar fora fecha', async () => {
    const dialogo = janela();
    dialogo.vm.open();
    await quadro();
    naTela('#nome').value = 'meio escrito';

    await tocar(naTela('[data-atender]'));
    expect(dialogo.emitted('close')).toBeUndefined();
    expect(naTela('#nome').value).toBe('meio escrito');

    await tocar(naTela('dialog'));
    expect(dialogo.emitted('close')).toHaveLength(1);
  });

  it('com o Tab, a volta da gaveta passa pelo cartão, nos dois sentidos', async () => {
    const painel = montar(SidePanel, {
      slots: { default: () => h('input', { id: 'campo' }) },
    });
    painel.vm.open();
    await quadro();
    const teclar = (el, shiftKey = false) => {
      el.focus();
      el.dispatchEvent(
        new KeyboardEvent('keydown', { key: 'Tab', shiftKey, bubbles: true })
      );
      return document.activeElement;
    };
    const fechar = naTela('[role="dialog"] button');

    expect(teclar(naTela('#campo'))).toBe(naTela('[data-atender]'));
    expect(teclar(naTela('[data-atender]'))).toBe(fechar);
    expect(teclar(fechar, true)).toBe(naTela('[data-atender]'));
    expect(teclar(naTela('[data-atender]'), true)).toBe(naTela('#campo'));
  });

  it('com o filtro aberto, que não prende o Tab, o foco sai do cartão sozinho', async () => {
    const filtro = document.createElement('div');
    filtro.setAttribute('data-janela-de-filtro', '');
    document.body.append(filtro);
    await quadro();
    expect(useJanelaAberta().gavetaAberta.value).toBe(true);

    const tab = new KeyboardEvent('keydown', {
      key: 'Tab',
      bubbles: true,
      cancelable: true,
    });
    naTela('[data-atender]').focus();
    naTela('[data-atender]').dispatchEvent(tab);
    expect(tab.defaultPrevented).toBe(false);
    filtro.remove();
  });

  it('avisa os cartões que há uma gaveta aberta, e só enquanto houver ligação', async () => {
    const { algoNaFrente, gavetaAberta } = useJanelaAberta();
    const painel = montar(SidePanel);
    painel.vm.open();
    await quadro();
    expect([algoNaFrente.value, gavetaAberta.value]).toEqual([true, true]);

    mocks.chamadas.hasIncomingCall = false;
    await nextTick();
    expect(algoNaFrente.value).toBe(false);
  });
});
