import {
  CORES,
  FERRAMENTAS,
  comecarMarca,
  continuarMarca,
  desenharMarcas,
  disporTexto,
  foiSoUmToque,
  marcaNoPonto,
  medidasDaMarca,
  pontoDoTeclado,
  pontoNaImagem,
  quebrarEmLinhas,
} from '../marcas';

const imagem = { largura: 1600, altura: 1000 };
const cor = CORES[0];
// Cada letra com 10 px, para a conta ser feita à mão.
const medir = texto => texto.length * 10;

const contextoFalso = () => {
  const chamadas = [];
  const alvo = { chamadas, measureText: texto => ({ width: medir(texto) }) };
  return new Proxy(alvo, {
    get: (objeto, nome) =>
      nome in objeto
        ? objeto[nome]
        : (...args) => chamadas.push([nome, ...args]),
  });
};

describe('marcas', () => {
  describe('pontoNaImagem', () => {
    const caixa = { left: 100, top: 50, width: 400, height: 250 };

    it('leva o ponto da tela para o pixel da imagem original', () => {
      expect(pontoNaImagem({ x: 300, y: 175 }, caixa, imagem)).toEqual({
        x: 800,
        y: 500,
      });
    });

    it('segura na borda o que passou da imagem', () => {
      expect(pontoNaImagem({ x: 0, y: 900 }, caixa, imagem)).toEqual({
        x: 0,
        y: 1000,
      });
    });
  });

  it('o traço e a letra crescem com a imagem e cabem na muito comprida', () => {
    const comum = medidasDaMarca(imagem);
    const maior = medidasDaMarca({ largura: 3200, altura: 2000 });
    const comprida = medidasDaMarca({ largura: 400, altura: 6000 });
    expect(maior.traco).toBeCloseTo(comum.traco * 2);
    expect(maior.letra).toBeCloseTo(comum.letra * 2);
    expect(comprida.letra).toBeLessThan(400 * 0.15);
  });

  it('a caneta junta os pontos e as outras guardam início e fim', () => {
    const ponto = { x: 1, y: 1 };
    const outro = { x: 90, y: 90 };
    const risco = continuarMarca(
      comecarMarca({ tipo: FERRAMENTAS.CANETA, cor, ponto }),
      outro
    );
    const seta = continuarMarca(
      comecarMarca({ tipo: FERRAMENTAS.SETA, cor, ponto }),
      outro
    );
    expect(risco.pontos).toEqual([ponto, outro]);
    expect(seta).toMatchObject({ inicio: ponto, fim: outro });
  });

  describe('círculo dando a volta no alvo', () => {
    // Volta em torno de (600, 300), com 220 x 120, começando em cima.
    const volta = quanto => {
      const pontos = Array.from({ length: 41 }, (_, passo) => {
        const angulo = (passo / 40) * quanto * Math.PI * 2 - Math.PI / 2;
        return {
          x: 600 + 110 * Math.cos(angulo),
          y: 300 + 60 * Math.sin(angulo),
        };
      });
      return pontos
        .slice(1)
        .reduce(
          continuarMarca,
          comecarMarca({ tipo: FERRAMENTAS.CIRCULO, cor, ponto: pontos[0] })
        );
    };

    it.each([1, 0.9, 1.1])('com %s volta, o círculo fica no alvo', quanto => {
      const marca = volta(quanto);
      expect(foiSoUmToque(marca, 32)).toBe(false);
      expect(marca.inicio.x).toBeCloseTo(490, -1);
      expect(marca.inicio.y).toBeCloseTo(240, -1);
      expect(marca.fim.x).toBeCloseTo(710, -1);
      expect(marca.fim.y).toBeCloseTo(360, -1);
    });

    it('arrastando de um canto ao outro, vale do começo ao fim', () => {
      const marca = [
        { x: 300, y: 250 },
        { x: 500, y: 300 },
      ].reduce(
        continuarMarca,
        comecarMarca({
          tipo: FERRAMENTAS.CIRCULO,
          cor,
          ponto: { x: 100, y: 200 },
        })
      );
      expect(marca).toMatchObject({
        inicio: { x: 100, y: 200 },
        fim: { x: 500, y: 300 },
      });
    });
  });

  it('separa o toque do arrasto, mesmo que o risco volte ao começo', () => {
    const inicio = { x: 10, y: 10 };
    const parada = comecarMarca({
      tipo: FERRAMENTAS.CIRCULO,
      cor,
      ponto: inicio,
    });
    expect(foiSoUmToque(parada, 8)).toBe(true);
    const volta = {
      tipo: FERRAMENTAS.CANETA,
      cor,
      pontos: [inicio, { x: 200, y: 10 }, inicio],
    };
    expect(foiSoUmToque(volta, 8)).toBe(false);
  });

  it('num toque só, o círculo fica em volta do ponto e a seta aponta para ele', () => {
    const ponto = { x: 800, y: 500 };
    const circulo = marcaNoPonto({
      tipo: FERRAMENTAS.CIRCULO,
      cor,
      ponto,
      imagem,
    });
    expect((circulo.inicio.x + circulo.fim.x) / 2).toBe(800);
    expect((circulo.inicio.y + circulo.fim.y) / 2).toBe(500);
    const seta = marcaNoPonto({ tipo: FERRAMENTAS.SETA, cor, ponto, imagem });
    expect(seta.fim).toEqual(ponto);
  });

  it('a cauda da seta fica dentro da imagem em qualquer canto', () => {
    [
      { x: 0, y: 0 },
      { x: 1600, y: 0 },
      { x: 0, y: 1000 },
      { x: 1600, y: 1000 },
    ].forEach(ponto => {
      const { inicio } = marcaNoPonto({
        tipo: FERRAMENTAS.SETA,
        cor,
        ponto,
        imagem,
      });
      expect(inicio.x).toBeGreaterThanOrEqual(0);
      expect(inicio.x).toBeLessThanOrEqual(1600);
      expect(inicio.y).toBeGreaterThanOrEqual(0);
      expect(inicio.y).toBeLessThanOrEqual(1000);
    });
  });

  it('pelo teclado, a segunda forma não cai em cima da primeira', () => {
    expect(pontoDoTeclado(0, imagem)).toEqual({ x: 800, y: 500 });
    expect(pontoDoTeclado(1, imagem)).not.toEqual(pontoDoTeclado(0, imagem));
  });

  describe('texto', () => {
    it('quebra entre palavras e parte a palavra que não cabe', () => {
      expect(quebrarEmLinhas(medir, 'clique aqui agora', 120)).toEqual([
        'clique aqui',
        'agora',
      ]);
      expect(quebrarEmLinhas(medir, 'abcdefgh', 30)).toEqual([
        'abc',
        'def',
        'gh',
      ]);
    });

    it('fica inteiro dentro da imagem mesmo tocando no canto', () => {
      const [linha] = disporTexto(
        medir,
        { texto: 'clique aqui', ponto: { x: 1600, y: 0 } },
        imagem
      );
      expect(linha.x + medir('clique aqui') / 2).toBeLessThanOrEqual(1600);
      expect(linha.y).toBeGreaterThan(0);
    });
  });

  it('desenha todas as marcas, na ordem em que foram feitas', () => {
    const contexto = contextoFalso();
    const ponto = { x: 800, y: 500 };
    desenharMarcas(
      contexto,
      [
        marcaNoPonto({ tipo: FERRAMENTAS.CIRCULO, cor, ponto, imagem }),
        marcaNoPonto({ tipo: FERRAMENTAS.SETA, cor, ponto, imagem }),
        { tipo: FERRAMENTAS.TEXTO, cor, ponto, texto: 'aqui' },
      ],
      imagem
    );
    const nomes = contexto.chamadas.map(([nome]) => nome);
    expect(nomes.indexOf('ellipse')).toBeLessThan(nomes.indexOf('lineTo'));
    expect(nomes.indexOf('lineTo')).toBeLessThan(nomes.indexOf('fillText'));
  });
});
