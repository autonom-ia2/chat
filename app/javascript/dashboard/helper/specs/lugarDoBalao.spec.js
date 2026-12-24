import { BALAO, lugarDoBalao } from '../lugarDoBalao';

const anel = { top: 200, left: 300, width: 160, height: 50 };

// Botões que ocupam as caixas dadas; o resto da janela é vazio.
const ocupar = caixas => {
  const botoes = caixas.map(caixa => {
    const el = document.createElement('button');
    el.getBoundingClientRect = () => caixa;
    return { el, caixa };
  });
  document.elementFromPoint = (x, y) =>
    botoes.find(
      ({ caixa: c }) =>
        x >= c.left && x <= c.right && y >= c.top && y <= c.bottom
    )?.el || null;
};

describe('lugarDoBalao', () => {
  afterEach(() => {
    delete document.elementFromPoint;
  });

  it('fica em cima e no meio quando não há nada ali', () => {
    expect(lugarDoBalao(anel)).toMatchObject({
      lado: 'acima',
      left: 300 + (160 - BALAO.largura) / 2,
      bottom: 205,
    });
  });

  it('desce quando em cima cobriria alguma coisa', () => {
    ocupar([{ left: 200, right: 600, top: 150, bottom: 199 }]);
    expect(lugarDoBalao(anel)).toMatchObject({ lado: 'abaixo', top: 245 });
  });

  it('vai para o lado quando em cima e embaixo estão ocupados', () => {
    ocupar([
      { left: 200, right: 600, top: 150, bottom: 199 },
      { left: 200, right: 600, top: 251, bottom: 300 },
    ]);
    expect(lugarDoBalao(anel)).toMatchObject({ lado: 'direita', left: 460 });
  });

  it('ao lado, não encosta na borda da janela', () => {
    const quaseNaPonta = {
      ...anel,
      left: window.innerWidth - anel.width - BALAO.largura - 2,
    };
    ocupar([
      { left: 0, right: window.innerWidth, top: 150, bottom: 199 },
      { left: 0, right: window.innerWidth, top: 251, bottom: 300 },
    ]);
    expect(lugarDoBalao(quaseNaPonta)).toMatchObject({
      lado: 'direita',
      right: window.innerWidth - 4,
    });
  });

  it('o balão largo não passa da borda da janela', () => {
    const naPonta = { ...anel, left: window.innerWidth - 170 };
    expect(lugarDoBalao(naPonta, 220)).toMatchObject({
      right: window.innerWidth - 4,
    });
  });

  it('sem lugar em volta, vai dentro do anel', () => {
    const cheio = {
      top: 4,
      left: 4,
      width: window.innerWidth - 8,
      height: window.innerHeight - 8,
    };
    expect(lugarDoBalao(cheio)).toMatchObject({ lado: 'dentro', top: 12 });
  });
});
