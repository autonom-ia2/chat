import { criarAbaixador, VOLUME_BAIXO } from '../abaixarQuandoElaFala';

// Cada trecho: [duração em ms, volume do microfone, volume do Guia], em quadros de 20 ms.
const rodar = trechos => {
  const mudancas = [];
  let agora = 0;
  const { quadro } = criarAbaixador({
    aoMudar: volume => mudancas.push([agora, volume]),
  });
  trechos.forEach(([ms, microfone, guia]) => {
    for (let i = 0; i < ms / 20; i += 1) {
      agora += 20;
      quadro(agora, microfone, guia);
    }
  });
  return mudancas;
};

describe('abaixarQuandoElaFala', () => {
  it('abaixa em até 120 ms quando ela fala por cima', () => {
    const [[quando, volume]] = rodar([
      [1000, 0.001, 0.1],
      [400, 0.08, 0.1],
    ]);
    expect(volume).toBe(VOLUME_BAIXO);
    expect(quando - 1000).toBeLessThanOrEqual(120);
  });

  it('volta logo depois de um "aham", com o Guia ainda falando', () => {
    const mudancas = rodar([
      [1000, 0.001, 0.1],
      [400, 0.08, 0.1],
      [1000, 0.001, 0.1],
    ]);
    expect(mudancas).toHaveLength(2);
    expect(mudancas[1][1]).toBe(1);
    expect(mudancas[1][0] - 1400).toBeLessThanOrEqual(920);
  });

  it('segura o resto da frase antiga e solta a resposta nova no volume normal', () => {
    const mudancas = rodar([
      [1000, 0.001, 0.1],
      [1200, 0.08, 0.1],
      [1000, 0.001, 0.1], // o modelo ainda não se calou
      [600, 0.001, 0],
      [500, 0.001, 0.1], // a resposta nova
    ]);
    expect(mudancas).toHaveLength(2);
    expect(mudancas[1][0]).toBeGreaterThan(3200);
    expect(mudancas[1][0]).toBeLessThan(3700);
  });

  it('não volta no meio de "espera… para um pouquinho"', () => {
    const mudancas = rodar([
      [1000, 0.001, 0.1],
      [500, 0.08, 0.1],
      [600, 0.001, 0.1],
      [500, 0.08, 0.1],
      [1000, 0.001, 0.1],
      [1000, 0.001, 0],
    ]);
    expect(mudancas).toHaveLength(2);
    expect(mudancas[1][0]).toBeGreaterThan(3600);
  });

  it('não deixa a resposta nova baixa quando ele já tinha se calado', () => {
    const mudancas = rodar([
      [1000, 0.001, 0.1],
      [1500, 0.08, 0.1],
      [500, 0.08, 0], // calou, e ela ainda fala
      [300, 0.08, 0.1], // a resposta começa por cima do fim da fala dela
      [2000, 0.001, 0.1],
    ]);
    expect(mudancas.at(-1)[1]).toBe(1);
    expect(mudancas.at(-1)[0] - 3300).toBeLessThanOrEqual(920);
  });

  it('não abaixa com o eco dele mesmo, um estalo ou o ruído da sala', () => {
    expect(rodar([[3000, 0.015, 0.1]])).toEqual([]);
    expect(
      rodar([
        [500, 0.001, 0.1],
        [60, 0.3, 0.1],
        [500, 0.001, 0.1],
      ])
    ).toEqual([]);
    expect(rodar([[3000, 0.01, 0.03]])).toEqual([]);
  });

  it('não mexe no volume quando ela fala com o Guia calado', () => {
    expect(
      rodar([
        [500, 0.001, 0],
        [1500, 0.08, 0],
      ])
    ).toEqual([]);
  });
});
