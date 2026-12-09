import { saiDaConversa } from '../lugarDaLigacao';
import { ESTADOS } from '../estados';

// #3530 — na conversa da ligação, depois que a agente de IA atende, o cartão sai: o balão da ligação já mostra.
describe('saiDaConversa', () => {
  it('sai quando a agente de IA atendeu', () => {
    expect(saiDaConversa({ estado: ESTADOS.POR_COLEGA, agenteIa: true })).toBe(
      true
    );
  });

  it('fica quando uma pessoa atendeu ou ainda toca', () => {
    expect(saiDaConversa({ estado: ESTADOS.POR_COLEGA, agenteIa: false })).toBe(
      false
    );
    expect(saiDaConversa({ estado: ESTADOS.TOCANDO, agenteIa: false })).toBe(
      false
    );
  });
});
