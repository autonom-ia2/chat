import { baixarTeclado } from '../estaEscrevendo';

// O campo com lista de sugestões, dentro da janela antiga (`Modal.vue` não deixa o `mousedown` subir).
describe('baixarTeclado', () => {
  let campo;
  let sugestao;
  let fora;
  let cartao;
  const lista = { aberta: true };
  const saiu = vi.fn();
  const escolheu = vi.fn();

  const disparar = (el, tipos) =>
    tipos.forEach(tipo =>
      el.dispatchEvent(
        new MouseEvent(tipo, { bubbles: true, cancelable: true })
      )
    );
  const tocar = el =>
    disparar(el, ['pointerdown', 'pointerup', 'mousedown', 'mouseup', 'click']);

  beforeEach(() => {
    vi.useFakeTimers();
    vi.clearAllMocks();
    lista.aberta = true;
    document.body.innerHTML =
      '<div id="janela"><input value="mar"><ul><li>Marina</li></ul><p>fora</p></div><div data-ligacao-na-frente><button>Recusar</button></div>';
    campo = document.querySelector('input');
    sugestao = document.querySelector('li');
    fora = document.querySelector('p');
    cartao = document.querySelector('[data-ligacao-na-frente] button');
    campo.addEventListener('blur', () => {
      saiu();
      lista.aberta = false;
    });
    sugestao.addEventListener('mousedown', evento => {
      evento.preventDefault();
      if (lista.aberta) escolheu();
    });
    document
      .querySelector('#janela')
      .addEventListener('mousedown', evento => evento.stopPropagation());
    campo.focus();
    baixarTeclado();
  });

  afterEach(() => {
    tocar(document.body);
    vi.useRealTimers();
    document.body.innerHTML = '';
  });

  it('desce o teclado sem avisar que a pessoa saiu do campo', () => {
    expect(document.activeElement).not.toBe(campo);
    expect(saiu).not.toHaveBeenCalled();
  });

  it('tocar na sugestão a escolhe e não salva o texto pela metade', () => {
    tocar(sugestao);
    vi.runAllTimers();
    expect(escolheu).toHaveBeenCalledTimes(1);
    expect(saiu).not.toHaveBeenCalled();
  });

  it('tocar fora fecha a lista e avisa a saída uma vez só', () => {
    tocar(fora);
    vi.runAllTimers();
    tocar(fora);
    vi.runAllTimers();
    expect(lista.aberta).toBe(false);
    expect(saiu).toHaveBeenCalledTimes(1);
  });

  it('no iPhone, tocar numa área que não é botão também é sair', () => {
    disparar(fora, ['pointerdown', 'pointerup']);
    vi.runAllTimers();
    expect(saiu).toHaveBeenCalledTimes(1);
  });

  it('rolar a tela não é sair', () => {
    disparar(fora, ['pointerdown', 'pointercancel']);
    vi.runAllTimers();
    expect(saiu).not.toHaveBeenCalled();
  });

  it('o botão tocado já encontra o texto salvo', () => {
    let avisosAntesDoBotao;
    fora.addEventListener('click', () => {
      avisosAntesDoBotao = saiu.mock.calls.length;
    });
    tocar(fora);
    expect(avisosAntesDoBotao).toBe(1);
  });

  it('mexer no cartão da ligação não é sair', () => {
    tocar(cartao);
    vi.runAllTimers();
    expect(saiu).not.toHaveBeenCalled();
  });

  it('voltar ao campo não é sair', () => {
    disparar(campo, ['pointerdown', 'pointerup', 'mousedown']);
    campo.focus();
    disparar(campo, ['mouseup', 'click']);
    vi.runAllTimers();
    expect(saiu).not.toHaveBeenCalled();
  });
});
