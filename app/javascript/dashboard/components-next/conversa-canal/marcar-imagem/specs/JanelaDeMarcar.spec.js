import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import JanelaDeMarcar from '../JanelaDeMarcar.vue';
import {
  GrandeDemaisParaOAparelho,
  QUALIDADE_MENOR,
  cabeNoAparelho,
  gerarImagemMarcada,
} from '../imagemMarcada';

withFullI18n('pt_BR');

vi.mock('../imagemMarcada', async original => ({
  ...(await original()),
  cabeNoAparelho: vi.fn(),
  gerarImagemMarcada: vi.fn(),
}));
// O tamanho da área vem do navegador; aqui a imagem de 800 x 400 ocupa a metade.
vi.mock('@vueuse/core', async original => {
  const { ref } = await import('vue');
  return {
    ...(await original()),
    useElementSize: () => ({ width: ref(400), height: ref(400) }),
  };
});

const CAIXA = {
  left: 0,
  top: 0,
  right: 400,
  bottom: 200,
  width: 400,
  height: 200,
};
const arquivo = new File(['marcada'], 'image.png', { type: 'image/png' });

const abrir = async (
  aoSalvar = vi.fn().mockResolvedValue(),
  tipo = 'image/png'
) => {
  const janela = mount(JanelaDeMarcar, {
    attachTo: document.body,
    props: { src: 'data:,', nome: 'image.png', tipo, aoSalvar },
    global: {
      plugins: [createStore({ getters: { 'accounts/isRTL': () => false } })],
      // O stub de teleport recria a janela a cada desenho e perde o foco.
      stubs: { TeleportWithDirection: { template: '<div><slot /></div>' } },
    },
  });
  const foto = janela.find('img');
  Object.defineProperty(foto.element, 'naturalWidth', { value: 800 });
  Object.defineProperty(foto.element, 'naturalHeight', { value: 400 });
  await foto.trigger('load');
  return janela;
};

const ponteiro = (tipo, x, y) =>
  Object.assign(
    new MouseEvent(tipo, { clientX: x, clientY: y, button: 0, bubbles: true }),
    { isPrimary: true, pointerId: 1 }
  );
const arrastar = async (janela, de, ate) => {
  const area = janela.find('[data-area-da-imagem]').element;
  area.setPointerCapture = () => {};
  area.dispatchEvent(ponteiro('pointerdown', ...de));
  area.dispatchEvent(ponteiro('pointermove', ...ate));
  area.dispatchEvent(ponteiro('pointerup', ...ate));
  await flushPromises();
};
// A janela vem primeiro; a pergunta "Descartar as marcas?" é a segunda.
const perguntou = janela => janela.findAll('dialog')[1].element.open === true;
const marcasEnviadas = () => gerarImagemMarcada.mock.calls.at(-1)[0].marcas;

describe('JanelaDeMarcar', () => {
  let janela;

  beforeEach(() => {
    HTMLDialogElement.prototype.showModal = vi.fn(function abre() {
      this.open = true;
    });
    HTMLDialogElement.prototype.close = vi.fn(function fecha() {
      this.open = false;
    });
    HTMLCanvasElement.prototype.getBoundingClientRect = () => CAIXA;
    HTMLCanvasElement.prototype.getContext = () =>
      new Proxy(
        {},
        {
          get: (alvo, nome) =>
            nome === 'measureText' ? () => ({ width: 10 }) : () => {},
          set: () => true,
        }
      );
    gerarImagemMarcada.mockReset().mockResolvedValue(arquivo);
    cabeNoAparelho.mockReturnValue(true);
  });
  afterEach(() => janela?.unmount());

  it('sem marca, Pronto fecha sem gerar arquivo', async () => {
    const aoSalvar = vi.fn();
    janela = await abrir(aoSalvar);
    await janela.find('[data-pronto]').trigger('click');
    expect(gerarImagemMarcada).not.toHaveBeenCalled();
    expect(aoSalvar).not.toHaveBeenCalled();
    expect(janela.emitted('fechar')).toHaveLength(1);
  });

  it('guarda o círculo em pixels da imagem original e entrega o arquivo marcado', async () => {
    const aoSalvar = vi.fn().mockResolvedValue();
    janela = await abrir(aoSalvar);
    await arrastar(janela, [100, 50], [200, 100]);
    await janela.find('[data-pronto]').trigger('click');
    await flushPromises();
    expect(marcasEnviadas()).toEqual([
      expect.objectContaining({
        tipo: 'circulo',
        inicio: { x: 200, y: 100 },
        fim: { x: 400, y: 200 },
      }),
    ]);
    expect(aoSalvar).toHaveBeenCalledWith(arquivo);
    expect(janela.emitted('fechar')).toHaveLength(1);
  });

  it('desfazer tira só a última marca, pelo botão e por Ctrl+Z', async () => {
    janela = await abrir();
    await arrastar(janela, [10, 10], [60, 60]);
    await arrastar(janela, [100, 50], [200, 100]);
    await arrastar(janela, [200, 100], [300, 150]);
    await janela.find('[data-desfazer]').trigger('click');
    await janela.find('dialog').trigger('keydown', { key: 'z', ctrlKey: true });
    await janela.find('[data-pronto]').trigger('click');
    expect(marcasEnviadas()).toHaveLength(1);
    expect(marcasEnviadas()[0].inicio).toEqual({ x: 20, y: 20 });
  });

  it('Ctrl+Z na pergunta ao Guia não tira a marca da imagem', async () => {
    janela = await abrir();
    await arrastar(janela, [10, 10], [60, 60]);
    const guia = document.createElement('div');
    guia.setAttribute('data-guia-na-tela', '');
    guia.innerHTML = '<textarea />';
    janela.find('dialog').element.appendChild(guia);
    guia.firstChild.dispatchEvent(
      new KeyboardEvent('keydown', { key: 'z', ctrlKey: true, bubbles: true })
    );
    await janela.find('[data-pronto]').trigger('click');
    expect(marcasEnviadas()).toHaveLength(1);
  });

  it('cancelar sem marca fecha; com marca pergunta antes', async () => {
    janela = await abrir();
    await janela.find('[data-cancelar]').trigger('click');
    expect(janela.emitted('fechar')).toHaveLength(1);
    expect(perguntou(janela)).toBe(false);

    await arrastar(janela, [100, 50], [200, 100]);
    await janela.find('[data-cancelar]').trigger('click');
    expect(janela.emitted('fechar')).toHaveLength(1);
    expect(perguntou(janela)).toBe(true);
    await janela.find('[data-descartar]').trigger('click');
    expect(janela.emitted('fechar')).toHaveLength(2);
    expect(gerarImagemMarcada).not.toHaveBeenCalled();
  });

  it('Esc com marca também pergunta', async () => {
    janela = await abrir();
    await arrastar(janela, [100, 50], [200, 100]);
    await janela.find('dialog').trigger('keydown', { key: 'Escape' });
    expect(janela.emitted('fechar')).toBeUndefined();
    expect(perguntou(janela)).toBe(true);
  });

  it('se a troca falhar, continua aberta com as marcas e deixa tentar de novo', async () => {
    const aoSalvar = vi
      .fn()
      .mockRejectedValueOnce(new Error('upload'))
      .mockResolvedValueOnce();
    janela = await abrir(aoSalvar);
    await arrastar(janela, [100, 50], [200, 100]);
    await janela.find('[data-pronto]').trigger('click');
    await flushPromises();
    expect(janela.find('[data-falhou]').exists()).toBe(true);
    expect(janela.emitted('fechar')).toBeUndefined();
    await janela.find('[data-pronto]').trigger('click');
    await flushPromises();
    expect(marcasEnviadas()).toHaveLength(1);
    expect(janela.emitted('fechar')).toHaveLength(1);
  });

  it('desfazer tira também o aviso de que não salvou', async () => {
    janela = await abrir(vi.fn().mockRejectedValue(new Error('upload')));
    await arrastar(janela, [100, 50], [200, 100]);
    await janela.find('[data-pronto]').trigger('click');
    await flushPromises();
    await janela.find('[data-desfazer]').trigger('click');
    expect(janela.find('[data-falhou]').exists()).toBe(false);
  });

  it('foto acima do limite é gerada de novo com qualidade menor', async () => {
    const aoSalvar = vi
      .fn()
      .mockRejectedValueOnce({ limite: 5 })
      .mockResolvedValueOnce();
    janela = await abrir(aoSalvar, 'image/jpeg');
    await arrastar(janela, [100, 50], [200, 100]);
    await janela.find('[data-pronto]').trigger('click');
    await flushPromises();
    expect(
      gerarImagemMarcada.mock.calls.map(([{ qualidade }]) => qualidade)
    ).toEqual([undefined, QUALIDADE_MENOR]);
    expect(janela.emitted('fechar')).toHaveLength(1);
  });

  it('diz quando a imagem marcada passou do limite da caixa', async () => {
    janela = await abrir(vi.fn().mockRejectedValue({ limite: 5 }));
    await arrastar(janela, [100, 50], [200, 100]);
    await janela.find('[data-pronto]').trigger('click');
    await flushPromises();
    expect(janela.find('[data-falhou]').text()).toContain('5 MB');
  });

  describe('imagem grande demais para o aparelho', () => {
    const conferir = async () => {
      expect(janela.text()).toContain(
        'grande demais para marcar neste aparelho'
      );
      expect(janela.find('[data-pronto]').exists()).toBe(false);
      expect(document.activeElement).toBe(janela.find('dialog').element);
      const fechar = janela.find('[data-cancelar]');
      expect(fechar.text()).toBe('Fechar');
      await fechar.trigger('click');
      expect(perguntou(janela)).toBe(false);
      expect(janela.emitted('fechar')).toHaveLength(1);
    };

    it('avisa logo ao abrir, antes de a pessoa marcar', async () => {
      cabeNoAparelho.mockReturnValue(false);
      janela = await abrir();
      await flushPromises();
      await conferir();
    });

    it('se só falhar ao gerar, também avisa e deixa fechar', async () => {
      gerarImagemMarcada.mockRejectedValue(new GrandeDemaisParaOAparelho());
      janela = await abrir();
      await arrastar(janela, [100, 50], [200, 100]);
      await janela.find('[data-pronto]').trigger('click');
      await flushPromises();
      await conferir();
    });
  });

  it('enquanto salva, não fecha, não aceita marca nova e mantém o foco', async () => {
    let terminar;
    const aoSalvar = () =>
      new Promise(resolve => {
        terminar = resolve;
      });
    janela = await abrir(aoSalvar);
    await arrastar(janela, [100, 50], [200, 100]);
    const pronto = janela.find('[data-pronto]');
    pronto.element.focus();
    await pronto.trigger('click');
    await flushPromises();
    expect(janela.text()).toContain('Salvando…');
    expect(pronto.element.disabled).toBe(false);
    expect(document.activeElement).toBe(pronto.element);
    await arrastar(janela, [10, 10], [60, 60]);
    await janela.find('canvas').trigger('keydown', { key: 'Enter' });
    expect(janela.find('[role="status"]').text()).toContain('imagem: 1.');
    await pronto.trigger('click');
    expect(gerarImagemMarcada).toHaveBeenCalledTimes(1);
    await janela.find('dialog').trigger('keydown', { key: 'Escape' });
    expect(janela.emitted('fechar')).toBeUndefined();
    terminar();
    await flushPromises();
    expect(janela.emitted('fechar')).toHaveLength(1);
  });

  it('pelo teclado, Enter na imagem coloca a forma escolhida; a caneta só avisa', async () => {
    janela = await abrir();
    await janela.find('canvas').trigger('keydown', { key: 'Enter' });
    await janela.find('[data-escolha="caneta"]').trigger('click');
    await janela.find('canvas').trigger('keydown', { key: 'Enter' });
    expect(janela.find('[role="status"]').text()).toContain(
      'só funciona com o mouse ou com o dedo'
    );
    await janela.find('[data-pronto]').trigger('click');
    expect(marcasEnviadas().map(({ tipo }) => tipo)).toEqual(['circulo']);
  });

  it('escreve onde tocou, e Pronto guarda o texto que ainda estava no campo', async () => {
    janela = await abrir();
    await janela.find('[data-escolha="texto"]').trigger('click');
    const area = janela.find('[data-area-da-imagem]').element;
    area.dispatchEvent(ponteiro('pointerdown', 200, 100));
    await flushPromises();
    await janela.find('[data-campo-do-texto]').setValue('  Clique aqui ');
    await janela.find('[data-pronto]').trigger('click');
    expect(marcasEnviadas()).toEqual([
      expect.objectContaining({
        tipo: 'texto',
        texto: 'Clique aqui',
        ponto: { x: 400, y: 200 },
      }),
    ]);
  });

  it('Cancelar no meio do texto larga só o texto', async () => {
    janela = await abrir();
    await arrastar(janela, [100, 50], [200, 100]);
    await janela.find('[data-escolha="texto"]').trigger('click');
    await janela.find('canvas').trigger('keydown', { key: 'Enter' });
    await flushPromises();
    await janela.find('[data-campo-do-texto]').setValue('sem querer');
    await janela.find('[data-cancelar]').trigger('click');
    expect(janela.emitted('fechar')).toBeUndefined();
    expect(janela.find('[data-campo-do-texto]').exists()).toBe(false);
    await janela.find('[data-pronto]').trigger('click');
    expect(marcasEnviadas().map(({ tipo }) => tipo)).toEqual(['circulo']);
  });

  it('se o navegador fechar a janela, ela reabre e pergunta pelas marcas', async () => {
    janela = await abrir();
    await arrastar(janela, [100, 50], [200, 100]);
    await janela.find('dialog').trigger('close');
    expect(janela.find('dialog').element.open).toBe(true);
    expect(janela.emitted('fechar')).toBeUndefined();
    expect(perguntou(janela)).toBe(true);
  });

  it('texto vazio não vira marca', async () => {
    janela = await abrir();
    await janela.find('[data-escolha="texto"]').trigger('click');
    await janela.find('canvas').trigger('keydown', { key: 'Enter' });
    await flushPromises();
    await janela.find('form').trigger('submit');
    await janela.find('[data-pronto]').trigger('click');
    expect(gerarImagemMarcada).not.toHaveBeenCalled();
  });

  it('tecla nenhuma chega aos atalhos do painel, nem com o foco solto', async () => {
    const atalhos = vi.fn();
    document.addEventListener('keydown', atalhos);
    const teclar = (alvo, extras) =>
      alvo.dispatchEvent(
        new KeyboardEvent('keydown', { bubbles: true, ...extras })
      );
    janela = await abrir();
    await arrastar(janela, [100, 50], [200, 100]);
    [
      document.body,
      janela.find('dialog').element,
      janela.find('[data-pronto]').element,
      janela.find('[data-continuar]').element,
    ].forEach(alvo => teclar(alvo, { key: 'l', altKey: true }));
    teclar(document.body, { key: 'z', ctrlKey: true });
    await flushPromises();
    expect(janela.find('[role="status"]').text()).toContain('imagem: 0.');
    expect(atalhos).not.toHaveBeenCalled();

    janela.unmount();
    janela = null;
    teclar(document.body, { key: 'l', altKey: true });
    expect(atalhos).toHaveBeenCalledTimes(1);
    document.removeEventListener('keydown', atalhos);
  });

  it('o Esc que fecha a janela não chega ao painel', async () => {
    const atalhos = vi.fn();
    document.addEventListener('keydown', atalhos);
    janela = await abrir();
    // Quem abriu tira a janela da tela assim que ela pede para fechar.
    let pedidos;
    janela.find('dialog').element.addEventListener('keydown', () => {
      pedidos = janela.emitted('fechar');
      janela.unmount();
    });
    janela
      .find('[data-pronto]')
      .element.dispatchEvent(
        new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })
      );
    expect(pedidos).toHaveLength(1);
    expect(atalhos).not.toHaveBeenCalled();
    janela = null;
    document.removeEventListener('keydown', atalhos);
  });

  it('colar e arrastar com a janela aberta não chegam à conversa', async () => {
    const conversa = vi.fn();
    document.addEventListener('paste', conversa);
    document.addEventListener('drop', conversa);
    janela = await abrir();
    [document.body, janela.find('dialog').element].forEach(alvo => {
      alvo.dispatchEvent(new Event('paste', { bubbles: true }));
      alvo.dispatchEvent(new Event('drop', { bubbles: true }));
    });
    expect(conversa).not.toHaveBeenCalled();
    janela.unmount();
    janela = null;
    document.body.dispatchEvent(new Event('paste', { bubbles: true }));
    expect(conversa).toHaveBeenCalledTimes(1);
    document.removeEventListener('paste', conversa);
    document.removeEventListener('drop', conversa);
  });
});
