import { nextTick, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { useLugarVazio } from '../useLugarVazio';

// #4178 — o balão de apresentação do Guia nunca fica em cima do que a pessoa usa.
const BARRA = { left: 0, right: 256, top: 0, bottom: 580 };
const BALAO = { left: 255, right: 543, top: 385, bottom: 518 };
const PAGINA = { left: 256, right: 1280, top: 0, bottom: 580 };
const CARTAO = { left: 280, right: 850, top: 100, bottom: 400 };

const pagina = ref('/primeiros-passos');
let naTela = [];
let wrapper;

const elemento = (html, caixa = CARTAO) => {
  const molde = document.createElement('div');
  molde.innerHTML = html;
  const el = molde.firstElementChild;
  el.getBoundingClientRect = () => caixa;
  document.body.append(el);
  return el;
};

const montar = () => {
  const barra = elemento('<aside></aside>', BARRA);
  const fundo = elemento('<main style="background: white"></main>', PAGINA);
  naTela = [fundo];
  wrapper = mount(
    {
      setup() {
        const balao = ref(null);
        const vazio = useLugarVazio(balao, {
          ativo: true,
          pagina,
          barraLateral: () => barra,
        });
        return { balao, vazio };
      },
      template:
        '<div ref="balao" :data-vazio="vazio"><button>Entendi</button></div>',
    },
    { attachTo: document.body }
  );
  wrapper.element.getBoundingClientRect = () => BALAO;
};

const telaParada = async () => {
  await vi.advanceTimersByTimeAsync(1000);
  await nextTick();
};
const aparece = () => wrapper.attributes('data-vazio') === 'true';
const chega = async el => {
  naTela = [el, ...naTela];
  window.dispatchEvent(new Event('resize'));
  await telaParada();
};

describe('useLugarVazio', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    window.innerWidth = 1280;
    pagina.value = '/primeiros-passos';
    document.elementsFromPoint = () => naTela;
    Range.prototype.getClientRects = () => [
      { left: 300, right: 500, top: 390, bottom: 410 },
    ];
    montar();
  });

  afterEach(() => {
    wrapper.unmount();
    document.body.innerHTML = '';
    delete document.elementsFromPoint;
    delete Range.prototype.getClientRects;
    vi.useRealTimers();
  });

  it('no fundo liso, aparece quando a tela para de mudar', async () => {
    expect(aparece()).toBe(false);
    await telaParada();
    expect(aparece()).toBe(true);
  });

  it.each([
    ['um passo escrito', '<p>Crie uma chave nova</p>'],
    ['um botão', '<div style="cursor: pointer"></div>'],
    ['um campo', '<input>'],
    ['a borda de um cartão', '<div style="border: 1px solid"></div>'],
    ['uma janela aberta', '<div style="position: fixed"></div>'],
  ])('não aparece em cima de %s', async (_, html) => {
    naTela = [elemento(html), ...naTela];
    await telaParada();
    expect(aparece()).toBe(false);
  });

  it('espera a tela terminar de carregar', async () => {
    const roda = elemento(
      '<div data-pagina><i class="animate-spin"></i></div>'
    );
    roda.firstElementChild.getClientRects = () => [{}];
    await telaParada();
    expect(aparece()).toBe(false);

    roda.remove();
    await telaParada();
    expect(aparece()).toBe(true);
  });

  it('não aparece no meio do carregamento', async () => {
    for (let vez = 0; vez < 5; vez += 1) {
      window.dispatchEvent(new Event('resize'));
      // eslint-disable-next-line no-await-in-loop
      await vi.advanceTimersByTimeAsync(500);
      expect(aparece()).toBe(false);
    }
    await telaParada();
    expect(aparece()).toBe(true);
  });

  it('aparece mesmo com algo se mexendo na barra lateral', async () => {
    for (let vez = 0; vez < 4; vez += 1) {
      document.querySelector('aside').style.width = `${vez}px`;
      // eslint-disable-next-line no-await-in-loop
      await vi.advanceTimersByTimeAsync(300);
    }
    expect(aparece()).toBe(true);
  });

  it('sai quando o menu da foto abre por cima do lugar dele', async () => {
    await telaParada();
    const barra = document.querySelector('aside');
    const menu = elemento('<ul><li style="cursor: pointer">Sair</li></ul>');
    naTela = [menu.firstElementChild, menu, ...naTela];
    barra.append(menu);
    await telaParada();
    expect(aparece()).toBe(false);
  });

  it('fica se algo muda dentro da barra lateral sem sair dela', async () => {
    await telaParada();
    document.querySelector('aside').append(document.createElement('p'));
    await telaParada();
    expect(aparece()).toBe(true);
  });

  it('fica se a tela só recarrega um pedaço longe dele', async () => {
    await telaParada();
    const roda = elemento(
      '<div data-pagina><i class="animate-spin"></i></div>'
    );
    roda.firstElementChild.getClientRects = () => [{}];
    await telaParada();
    expect(aparece()).toBe(true);
  });

  it('sai quando algo chega embaixo e só volta em outra página', async () => {
    await telaParada();
    const passo = elemento('<p>Crie uma chave nova</p>');
    await chega(passo);
    expect(aparece()).toBe(false);

    naTela = naTela.filter(el => el !== passo);
    passo.remove();
    await telaParada();
    expect(aparece()).toBe(false);

    pagina.value = '/settings/labels/list';
    await telaParada();
    expect(aparece()).toBe(true);
  });

  it.each(['transitionend', 'animationend', 'load'])(
    'sai de cima do que chegou sem mudar o HTML (%s)',
    async evento => {
      await telaParada();
      const painel = elemento('<div style="cursor: pointer"></div>');
      await telaParada();
      expect(aparece()).toBe(true);

      naTela = [painel, ...naTela];
      painel.dispatchEvent(new Event(evento));
      await telaParada();
      expect(aparece()).toBe(false);
    }
  );

  it('sai de cima do texto que cresceu no lugar', async () => {
    const texto = elemento('<p>Oi</p>');
    await telaParada();
    naTela = [texto, ...naTela];
    texto.firstChild.data = 'Crie uma chave nova e escolha sem expiração';
    await telaParada();
    expect(aparece()).toBe(false);
  });

  it('com o dedo ou o ponteiro nele, espera o toque terminar', async () => {
    await telaParada();
    await wrapper.trigger('pointerenter');
    await chega(elemento('<div style="cursor: pointer"></div>'));
    expect(aparece()).toBe(true);

    // O clique do toque só chega depois que o dedo sai.
    await wrapper.trigger('pointerleave');
    await vi.advanceTimersByTimeAsync(100);
    expect(aparece()).toBe(true);

    await telaParada();
    expect(aparece()).toBe(false);
  });

  it('o mouse esquecido nele não segura quem segue pelo teclado na página', async () => {
    await telaParada();
    await wrapper.trigger('pointerenter');
    document.body.dispatchEvent(
      new KeyboardEvent('keydown', { key: 'PageUp', bubbles: true })
    );
    await chega(elemento('<input>'));
    expect(aparece()).toBe(false);
  });

  it('com o foco nele, espera a pessoa sair', async () => {
    await telaParada();
    wrapper.get('button').element.focus();
    await chega(elemento('<div style="cursor: pointer"></div>'));
    expect(aparece()).toBe(true);

    wrapper.get('button').element.blur();
    await telaParada();
    expect(aparece()).toBe(false);
  });
});
