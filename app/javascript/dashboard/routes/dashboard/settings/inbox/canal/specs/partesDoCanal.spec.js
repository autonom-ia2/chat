import { VISAO_GERAL, partesDoCanal, parteDoEndereco } from '../partesDoCanal';

// #3669: as partes da tela do canal saem das abas que a tela de sempre mostraria para ele.
describe('partesDoCanal', () => {
  it('shows only the parts the channel has, with the Overview always first', () => {
    const partes = partesDoCanal(['inbox-settings', 'collaborators', 'csat']);

    expect(partes.map(({ chave }) => chave)).toEqual([
      VISAO_GERAL,
      'quem-atende',
      'horario',
      'mais-ajustes',
    ]);
    expect(partes.find(({ chave }) => chave === 'horario').abas).toEqual([
      'csat',
    ]);
  });

  it('opens the right part from a part name or an old tab key', () => {
    const partes = partesDoCanal(['connection', 'collaborators', 'ligacoes']);

    expect(parteDoEndereco(partes, 'ligacoes')).toBe('ligacoes');
    expect(parteDoEndereco(partes, 'collaborators')).toBe('quem-atende');
    expect(parteDoEndereco(partes, 'connection')).toBe(VISAO_GERAL);
  });

  it('falls back to the Overview for an empty or unknown address', () => {
    const partes = partesDoCanal(['collaborators']);

    expect(parteDoEndereco(partes, undefined)).toBe(VISAO_GERAL);
    expect(parteDoEndereco(partes, 'no-seu-site')).toBe(VISAO_GERAL);
  });
});
