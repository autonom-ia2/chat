// #3890 — o som de quem ouve chega em estéreo intercalado: o cliente à esquerda, quem atende à direita.
import { separarLados } from '../somDaEscuta';

describe('separarLados (#3890)', () => {
  it('separa os dois lados e mede o nível de cada um', () => {
    // 2 amostras por lado: cliente falando, atendente calado.
    const pcm = new Int16Array([16000, 0, -16000, 0]);

    const { cliente, atendente, niveis } = separarLados(pcm.buffer);

    expect(Array.from(cliente)).toEqual([16000 / 0x8000, -16000 / 0x8000]);
    expect(Array.from(atendente)).toEqual([0, 0]);
    expect(niveis.cliente).toBeGreaterThan(0.5);
    expect(niveis.atendente).toBe(0);
  });

  it('quadro vazio: nada para tocar, nível zero', () => {
    const { cliente, niveis } = separarLados(new ArrayBuffer(0));
    expect(cliente).toHaveLength(0);
    expect(niveis).toEqual({ cliente: 0, atendente: 0 });
  });
});
