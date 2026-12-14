import { TAXA, bytesDoWav } from '../paraWav16k';

// #3512: o motor só aceita WAV PCM 16 bits, mono, 16 kHz.
describe('música de espera em WAV 16 kHz', () => {
  it('monta o cabeçalho que o motor confere e limita as amostras', () => {
    const vista = new DataView(bytesDoWav(new Float32Array([0, 1, -1, 2])));
    const texto = (de, ate) =>
      String.fromCharCode(
        ...new Uint8Array(vista.buffer.slice(de, ate)).values()
      );

    expect(texto(0, 4)).toBe('RIFF');
    expect(texto(8, 16)).toBe('WAVEfmt ');
    expect(vista.getUint16(20, true)).toBe(1);
    expect(vista.getUint16(22, true)).toBe(1);
    expect(vista.getUint32(24, true)).toBe(TAXA);
    expect(vista.getUint16(34, true)).toBe(16);
    expect(texto(36, 40)).toBe('data');
    expect(vista.getUint32(40, true)).toBe(8);
    expect(vista.getInt16(46, true)).toBe(0x7fff);
    expect(vista.getInt16(48, true)).toBe(-0x8000);
    expect(vista.getInt16(50, true)).toBe(0x7fff);
  });
});
