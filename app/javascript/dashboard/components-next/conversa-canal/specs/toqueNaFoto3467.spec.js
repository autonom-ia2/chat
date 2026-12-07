import { ref } from 'vue';
import { useToqueNaFoto } from '../galeria/useToqueNaFoto';

// #3467 — no celular o painel trava o zoom da página; a foto da galeria aumenta pelo dedo, como no WhatsApp.
const AREA = { left: 0, top: 0, width: 400, height: 800 };
const elemento = { setPointerCapture: vi.fn() };

const preparar = ({ rtl = false } = {}) => {
  const passar = vi.fn();
  const area = ref({
    getBoundingClientRect: () => AREA,
    closest: seletor => (rtl && seletor === '[dir="rtl"]' ? {} : null),
  });
  return { passar, toque: useToqueNaFoto({ area, passar }) };
};

const evento = (id, x, y, pointerType = 'touch') => ({
  pointerId: id,
  clientX: x,
  clientY: y,
  pointerType,
  currentTarget: elemento,
});

const tocar = (toque, x, y) => {
  toque.aoEncostar(evento(1, x, y));
  toque.aoSoltar(evento(1, x, y));
};

const arrastar = (toque, de, ate) => {
  toque.aoEncostar(evento(1, ...de));
  toque.aoMover(evento(1, ...ate));
  toque.aoSoltar(evento(1, ...ate));
};

describe('useToqueNaFoto (#3467)', () => {
  it('dois toques aumentam para 2,5x no ponto tocado e dois toques voltam ao normal', () => {
    const { toque } = preparar();
    tocar(toque, 300, 400);
    tocar(toque, 300, 400);
    expect(toque.escala.value).toBe(2.5);
    // O ponto tocado (100 px à direita do centro) fica parado: desloca -150 px.
    expect(toque.estiloDoToque.value.transform).toBe(
      'translate(-150px, 0px) scale(2.5)'
    );

    tocar(toque, 300, 400);
    tocar(toque, 300, 400);
    expect(toque.escala.value).toBe(1);
  });

  it('abrir os dedos aumenta, até 4x', () => {
    const { toque } = preparar();
    toque.aoEncostar(evento(1, 180, 400));
    toque.aoEncostar(evento(2, 220, 400));
    toque.aoMover(evento(1, 100, 400));
    toque.aoMover(evento(2, 300, 400));
    expect(toque.escala.value).toBe(4);
    toque.aoSoltar(evento(1, 100, 400));
    toque.aoSoltar(evento(2, 300, 400));
    expect(toque.escala.value).toBe(4);
  });

  it('arrastar para o lado com a foto no tamanho normal passa a foto', () => {
    const { toque, passar } = preparar();
    arrastar(toque, [300, 400], [150, 410]);
    expect(passar).toHaveBeenCalledWith(1);
    arrastar(toque, [100, 400], [250, 400]);
    expect(passar).toHaveBeenLastCalledWith(-1);
  });

  it('com a foto aumentada, arrastar move a foto e não passa', () => {
    const { toque, passar } = preparar();
    toque.aproximar();
    arrastar(toque, [200, 400], [120, 400]);
    expect(passar).not.toHaveBeenCalled();
    expect(toque.estiloDoToque.value.transform).toBe(
      'translate(-80px, 0px) scale(1.5)'
    );
  });

  it('a foto aumentada não anda além da borda', () => {
    const { toque } = preparar();
    toque.aproximar();
    arrastar(toque, [200, 400], [-400, 400]);
    // Folga com 1,5x numa área de 400 px: (1,5 - 1) * 400 / 2 = 100 px.
    expect(toque.estiloDoToque.value.transform).toBe(
      'translate(-100px, 0px) scale(1.5)'
    );
  });

  it('aproximar e afastar do menu andam de 0,5 em 0,5, entre 1x e 4x', () => {
    const { toque } = preparar();
    toque.afastar();
    expect(toque.escala.value).toBe(1);
    toque.aproximar();
    toque.aproximar();
    expect(toque.escala.value).toBe(2);
    toque.aproximar();
    toque.aproximar();
    toque.aproximar();
    toque.aproximar();
    expect(toque.escala.value).toBe(4);
    toque.aproximar();
    expect(toque.escala.value).toBe(4);
  });

  it('mouse não passa por aqui: segue o zoom de sempre', () => {
    const { toque, passar } = preparar();
    toque.aoEncostar(evento(1, 300, 400, 'mouse'));
    toque.aoMover(evento(1, 100, 400, 'mouse'));
    toque.aoSoltar(evento(1, 100, 400, 'mouse'));
    expect(passar).not.toHaveBeenCalled();
    expect(toque.escala.value).toBe(1);
  });

  it('pinça que termina com um dedo de cada vez não troca de foto nem faz a foto pular', () => {
    const { toque, passar } = preparar();
    toque.aoEncostar(evento(1, 150, 400));
    toque.aoEncostar(evento(2, 250, 400));
    toque.aoMover(evento(1, 100, 400));
    toque.aoMover(evento(2, 300, 400));
    // Volta ao normal com os dedos ainda separados.
    toque.aoMover(evento(1, 190, 400));
    toque.aoMover(evento(2, 210, 400));
    toque.aoSoltar(evento(1, 190, 400));
    toque.aoSoltar(evento(2, 290, 400));
    expect(passar).not.toHaveBeenCalled();
    expect(toque.escala.value).toBe(1);
  });

  it('o dedo que sobra da pinça move a foto a partir de onde está', () => {
    const { toque } = preparar();
    toque.aoEncostar(evento(1, 150, 400));
    toque.aoEncostar(evento(2, 250, 400));
    toque.aoMover(evento(1, 100, 400));
    toque.aoMover(evento(2, 300, 400));
    toque.aoSoltar(evento(1, 100, 400));
    const antes = toque.estiloDoToque.value.transform;
    toque.aoMover(evento(2, 300, 400));
    expect(toque.estiloDoToque.value.transform).toBe(antes);
  });

  it('toque cancelado pelo sistema não troca de foto', () => {
    const { toque, passar } = preparar();
    toque.aoEncostar(evento(1, 300, 400));
    toque.aoMover(evento(1, 150, 400));
    toque.aoCancelar(evento(1, 150, 400));
    toque.aoSoltar(evento(1, 150, 400));
    expect(passar).not.toHaveBeenCalled();
  });

  it('diz se o último toque foi do dedo, para o duplo clique do mouse não somar zoom', () => {
    const { toque } = preparar();
    toque.aoEncostar(evento(1, 300, 400));
    expect(toque.veioDoDedo()).toBe(true);
    toque.aoEncostar(evento(2, 300, 400, 'mouse'));
    expect(toque.veioDoDedo()).toBe(false);
  });

  it('da direita para a esquerda, arrastar para a esquerda volta, como as setas', () => {
    const { toque, passar } = preparar({ rtl: true });
    arrastar(toque, [300, 400], [150, 410]);
    expect(passar).toHaveBeenCalledWith(-1);
  });
});
