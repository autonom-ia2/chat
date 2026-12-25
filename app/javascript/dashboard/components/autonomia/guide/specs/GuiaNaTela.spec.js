import { nextTick, reactive, ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Modal from 'dashboard/components/Modal.vue';
import { declararContexto } from 'dashboard/composables/useContextoDaTela';
import { JANELA_DO_GUIA } from 'dashboard/composables/useJanelaAberta';
import { usePassosDoGuia } from 'dashboard/composables/usePassosDoGuia';
import { useGuideHighlight } from 'dashboard/store/modules/guideHighlight';
import { useTelaComGuia } from '../telaComGuia';
import GuiaNaTela from '../GuiaNaTela.vue';

// #4084 (3.2) — no celular, os passos ficam a um toque enquanto a pessoa faz, e
// mexer neles nunca fecha o formulário nem apaga o que ela digitou.
const rota = reactive({ path: '/app/accounts/1/settings/labels', query: {} });
const irPara = vi.hoisted(() => vi.fn());
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: irPara, currentRoute: { value: rota } }),
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: chave => chave }) }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: getter => ref(getter === 'getCurrentAccountId' ? 1 : false),
}));
let mockAberto;
const abrirGuia = vi.fn();
vi.mock('dashboard/composables/usePainelDoGuia', () => ({
  usePainelDoGuia: () => {
    mockAberto = mockAberto || ref(false);
    return { aberto: mockAberto, abrir: abrirGuia };
  },
}));
vi.mock('../AutonomiaGuideContainer.vue', () => ({
  default: { template: '<div />' },
}));
let mockAvisos;
vi.mock('../useAvisosDoGuia', () => ({
  useAvisosDoGuia: () => {
    mockAvisos = mockAvisos || ref(0);
    return { quantidade: mockAvisos };
  },
}));

const LISTA = '1. Toque em **Adicionar**.\n2. Escreva o nome.';
const largura = window.innerWidth;
const global = {
  mocks: { $t: chave => chave },
  directives: {
    dompurifyHtml: (el, { value }) => {
      el.innerHTML = value;
    },
  },
};
const { passos, guardar, tirar } = usePassosDoGuia();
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

describe('GuiaNaTela', () => {
  let guia;
  let tela;

  beforeEach(async () => {
    window.innerWidth = 390;
    window.dispatchEvent(new Event('resize'));
    Element.prototype.getClientRects = () => [{}];
    HTMLDialogElement.prototype.showModal = function abrir() {
      this.setAttribute('open', '');
    };
    HTMLDialogElement.prototype.close = function fechar() {
      this.removeAttribute('open');
    };
    guia = mount(GuiaNaTela, { attachTo: document.body, global });
    guardar({
      texto: LISTA,
      destaque: 'settings-add-label',
      enderecos: [rota.path],
    });
    await nextTick();
  });
  afterEach(() => {
    tela?.unmount();
    guia.unmount();
    tirar();
    document.body.innerHTML = '';
  });
  afterAll(() => {
    window.innerWidth = largura;
    delete Element.prototype.getClientRects;
  });

  it('um toque abre os passos, outro esconde', async () => {
    expect(naTela('[data-ver-passos]').textContent).toContain('PASSOS.VER');
    expect(naTela('ol')).toBeNull();

    const { state } = useGuideHighlight();
    const antes = state.nonce;
    await tocar('[data-ver-passos]');
    expect(document.querySelectorAll('ol li')).toHaveLength(2);
    // O "é aqui" acende de novo: a tela encolheu e o botão pode ter descido.
    expect(state.nonce).toBe(antes + 1);

    await tocar('[data-esconder-passos]');
    expect(naTela('ol')).toBeNull();
    expect(naTela('[data-ver-passos]')).not.toBeNull();
  });

  it('o X tira a barra; "Perguntar ao Guia" abre o Guia', async () => {
    await tocar('[data-ver-passos]');
    await tocar('[data-perguntar-ao-guia]');
    expect(abrirGuia).toHaveBeenCalledTimes(1);

    await tocar('[data-esconder-passos]');
    await tocar('[data-tirar-passos]');
    expect(passos.value).toBeNull();
    expect(naTela('[data-guia-passos]')).toBeNull();
  });

  it('some onde o Guia já está, devolve o lugar dela, e volta com os mesmos passos', async () => {
    const ALTURA = 56;
    class ComAltura {
      constructor(avisar) {
        this.avisar = avisar;
      }

      observe(target) {
        const tamanho = [{ inlineSize: 390, blockSize: ALTURA }];
        this.avisar([
          {
            target,
            borderBoxSize: tamanho,
            contentBoxSize: tamanho,
            contentRect: { width: 390, height: ALTURA },
          },
        ]);
      }

      disconnect() {
        this.avisar = null;
      }
    }
    vi.stubGlobal('ResizeObserver', ComAltura);
    guia.unmount();
    guia = mount(GuiaNaTela, { attachTo: document.body, global });
    await flushPromises();
    const espaco = () =>
      document.documentElement.style.getPropertyValue('--guia-embaixo');
    expect(espaco()).toBe(`${ALTURA}px`);

    abrirGuia.mockClear();
    tela = mount({
      setup() {
        useTelaComGuia();
        return () => null;
      },
    });
    await flushPromises();
    expect(naTela('[data-guia-passos]')).toBeNull();
    expect(espaco()).toBe('');

    // "Fazer sozinho": a tela sai e o endereço é o mesmo.
    tela.unmount();
    tela = null;
    await flushPromises();
    expect(naTela('[data-ver-passos]')).not.toBeNull();
    expect(espaco()).toBe(`${ALTURA}px`);
    expect(mockAberto.value).toBe(false);
    expect(abrirGuia).not.toHaveBeenCalled();
    await tocar('[data-ver-passos]');
    expect(document.querySelectorAll('ol li')).toHaveLength(2);
    vi.unstubAllGlobals();
  });

  it('some também na rota que traz o Guia embutido', async () => {
    rota.meta = { guiaEmbutido: true };
    guia.unmount();
    guia = mount(GuiaNaTela, { attachTo: document.body, global });
    await flushPromises();
    expect(naTela('[data-guia-passos]')).toBeNull();
    delete rota.meta;
  });

  it('aviso novo: só um ponto na barra, e o número em "Perguntar ao Guia"', async () => {
    mockAvisos.value = 2;
    await nextTick();
    expect(naTela('[data-ver-passos] [data-guia-ponto]')).not.toBeNull();
    expect(naTela('[data-ver-passos] [data-guia-numero]')).toBeNull();

    await tocar('[data-ver-passos]');
    expect(
      naTela('[data-perguntar-ao-guia] [data-guia-numero]').textContent
    ).toContain('2');
    mockAvisos.value = 0;
  });

  it('lista mais alta que o espaço mostra que tem mais, até o fim', async () => {
    const medida = (nome, valor) =>
      vi.spyOn(Element.prototype, nome, 'get').mockReturnValue(valor);
    const medidas = [medida('scrollHeight', 400), medida('clientHeight', 200)];
    await tocar('[data-ver-passos]');
    expect(naTela('[data-tem-mais]')).not.toBeNull();

    const lista = naTela('[data-tem-mais]').previousElementSibling;
    lista.scrollTop = 200;
    lista.dispatchEvent(new Event('scroll'));
    await nextTick();
    expect(naTela('[data-tem-mais]')).toBeNull();
    medidas.forEach(espiao => espiao.mockRestore());
  });

  it('sai enquanto a pessoa escreve e só volta depois que ela termina', async () => {
    vi.useFakeTimers();
    const campo = document.createElement('input');
    document.body.appendChild(campo);

    campo.focus();
    await nextTick();
    expect(naTela('[data-guia-passos]')).toBeNull();

    campo.blur();
    await nextTick();
    expect(naTela('[data-guia-passos]')).toBeNull();
    vi.advanceTimersByTime(300);
    await nextTick();
    expect(naTela('[data-guia-passos]')).not.toBeNull();
    vi.useRealTimers();
  });

  it('depois de digitar, os passos voltam no ponto em que a pessoa lia', async () => {
    await tocar('[data-ver-passos]');
    const lista = () => naTela('ol').parentElement.parentElement;
    lista().scrollTop = 120;
    lista().dispatchEvent(new Event('scroll'));

    vi.useFakeTimers();
    const campo = document.createElement('input');
    document.body.appendChild(campo);
    campo.focus();
    await nextTick();
    expect(naTela('ol')).toBeNull();
    campo.blur();
    vi.advanceTimersByTime(300);
    vi.useRealTimers();
    await flushPromises();
    expect(lista().scrollTop).toBe(120);

    // Outro lugar da mesma resposta continua no passo; resposta nova, não.
    guardar({ texto: LISTA, enderecos: [rota.path] });
    await flushPromises();
    await tocar('[data-ver-passos]');
    expect(lista().scrollTop).toBe(120);

    guardar({ texto: `${LISTA}\n3. Salve.`, enderecos: [rota.path] });
    await flushPromises();
    await tocar('[data-ver-passos]');
    expect(lista().scrollTop).toBe(0);
  });

  // #4083 — o servidor não confirmou o pedido de dois clientes: visto um, o outro fica a um toque.
  describe('clientes para conferir', () => {
    const cliente = (chave, nome) => ({
      chave,
      card: chave,
      rotulo: `Ver o card de ${nome}`,
      alvo: { name: 'crm_kanban_index', query: { card_id: chave } },
    });
    const RITA = cliente('7', 'Rita');
    const MARCOS = cliente('9', 'Marcos');
    const aberto = ref(7);
    const abrir = async (id, endereco = {}) => {
      aberto.value = id;
      rota.query = endereco;
      await flushPromises();
    };
    beforeEach(async () => {
      irPara.mockClear();
      tela = mount({
        setup: () => {
          declararContexto({
            aberto: () => [{ recurso: 'crm/cards', id: aberto.value }],
          });
          return () => null;
        },
      });
      await abrir(7);
      guardar({
        texto: 'Toque abaixo para ver.',
        enderecos: [rota.path],
        aConferir: [RITA, MARCOS],
        vendo: RITA.chave,
      });
      await nextTick();
    });

    it('a barra é o botão do próximo; visto o último, volta a ser "Ver a resposta"', async () => {
      expect(naTela('[data-ver-proximo]').textContent).toContain(MARCOS.rotulo);

      await tocar('[data-ver-proximo]');
      expect(irPara).toHaveBeenCalledWith(MARCOS.alvo);
      await abrir(9, { card_id: '9' });
      expect(naTela('[data-ver-proximo]')).toBeNull();
      expect(naTela('[data-ver-passos]').textContent).toContain('VER_RESPOSTA');
    });

    it('"Continuar editando" não abriu o card: o botão dele continua', async () => {
      await tocar('[data-ver-proximo]');
      await abrir(7, { card_id: '9' });
      await abrir(7);
      expect(naTela('[data-ver-proximo]').textContent).toContain(MARCOS.rotulo);

      // "Sair sem salvar": ele abre sem passar pelo endereço.
      await tocar('[data-ver-proximo]');
      await abrir(9);
      expect(naTela('[data-ver-proximo]')).toBeNull();
    });

    it('o card que já estava aberto só conta se a pessoa tocou no botão dele', async () => {
      const resposta = {
        mensagem: 2,
        texto: 'Toque abaixo para ver.',
        enderecos: [rota.path],
        aConferir: [RITA, MARCOS],
      };
      guardar({ ...resposta, vendo: MARCOS.chave });
      await abrir(9, { card_id: '9' });
      expect(naTela('[data-ver-proximo]').textContent).toContain(RITA.rotulo);

      await abrir(7);
      guardar({ ...resposta, mensagem: 3, vendo: RITA.chave });
      await abrir(7, { card_id: '7' });
      await abrir(undefined);
      expect(naTela('[data-ver-proximo]').textContent).toContain(MARCOS.rotulo);
    });

    it('"Toque abaixo" tem os botões abaixo, e tocar num deles mostra a tela', async () => {
      await tocar('[data-ver-passos]');
      const botoes = [...document.querySelectorAll('[data-a-conferir]')];
      expect(botoes.map(botao => botao.textContent.trim())).toEqual([
        RITA.rotulo,
        MARCOS.rotulo,
      ]);

      await tocar('[data-a-conferir]');
      expect(irPara).toHaveBeenCalledWith(RITA.alvo);
      expect(naTela('[data-a-conferir]')).toBeNull();
    });

    it('com um formulário no meio da tela, a barra não leva a pessoa embora', async () => {
      tela.unmount();
      tela = mount(Dialog, {
        attachTo: document.body,
        slots: { default: '<input id="nome" />' },
        global: { ...global, stubs: { teleport: false } },
      });
      tela.vm.open();
      await quadro();
      expect(naTela('[data-ver-proximo]')).toBeNull();
      expect(naTela('[data-ver-passos]')).not.toBeNull();
    });
  });

  const JANELAS = {
    'janela nativa': async fechou => {
      tela = mount(Dialog, {
        attachTo: document.body,
        props: { onClose: fechou },
        slots: { default: '<input id="nome" />' },
        global: { ...global, stubs: { teleport: false } },
      });
      tela.vm.open();
    },
    'janela antiga': async fechou => {
      tela = mount(Modal, {
        attachTo: document.body,
        props: { show: true, onClose: fechou },
        slots: { default: '<input id="nome" />' },
        global,
      });
    },
  };

  it.each(Object.keys(JANELAS))(
    '%s: ler e esconder os passos não fecha nem apaga o que foi digitado',
    async tipo => {
      const fechou = vi.fn();
      await JANELAS[tipo](fechou);
      await quadro();
      naTela('#nome').value = 'cliente novo';
      expect(naTela('[data-tirar-passos]')).toBeNull();

      await tocar('[data-ver-passos]');
      expect(document.querySelectorAll('ol li')).toHaveLength(2);
      await tocar('[data-esconder-passos]');

      expect(fechou).not.toHaveBeenCalled();
      expect(naTela('#nome').value).toBe('cliente novo');
    }
  );

  it('não entra na janela que o próprio Guia abriu: ela fica na frente dele', async () => {
    tela = mount(Dialog, {
      attachTo: document.body,
      global: {
        ...global,
        stubs: { teleport: false },
        provide: { [JANELA_DO_GUIA]: true },
      },
    });
    tela.vm.open();
    await quadro();
    expect(naTela('dialog[open]')).not.toBeNull();
    expect(naTela('dialog [data-guia-passos]')).toBeNull();
  });

  it('entra na janela nativa, que trava o que está fora, e volta quando ela fecha', async () => {
    await JANELAS['janela nativa'](vi.fn());
    await quadro();
    expect(naTela('dialog [data-guia-passos]')).not.toBeNull();

    tela.vm.close();
    await quadro();
    expect(naTela('dialog [data-guia-passos]')).toBeNull();
    expect(naTela('[data-guia-passos]')).not.toBeNull();
  });

  it('desistir de anexar um arquivo no Guia não fecha a janela em volta', async () => {
    await JANELAS['janela nativa'](vi.fn());
    await quadro();
    const cancelou = vi.fn();
    naTela('dialog[open]').addEventListener('cancel', cancelou);
    naTela('dialog [data-guia-passos]').dispatchEvent(
      new Event('cancel', { bubbles: true })
    );
    expect(cancelou).not.toHaveBeenCalled();
  });

  it('fechar o formulário deixa os passos no ponto em que a pessoa lia', async () => {
    await JANELAS['janela nativa'](vi.fn());
    await quadro();
    await tocar('[data-ver-passos]');
    const lista = naTela('ol').parentElement.parentElement;
    lista.scrollTop = 120;
    lista.dispatchEvent(new Event('scroll'));

    // No navegador, o que está dentro de uma janela fechada lê rolagem zero.
    tela.vm.close();
    lista.scrollTop = 0;
    await quadro();
    expect(naTela('dialog ol')).toBeNull();
    expect(lista.scrollTop).toBe(120);
  });

  it('não entra na janela de novidades', async () => {
    const novidade = document.createElement('dialog');
    novidade.setAttribute('data-novidade', '');
    document.body.appendChild(novidade);
    novidade.showModal();
    await quadro();
    expect(naTela('dialog [data-guia-passos]')).toBeNull();
  });
});
