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

  // #4012: só o Instagram com a flag traz a aba; o cabeçalho da parte tem uma frase própria.
  it('puts Trazer conversas between who answers and the hours', () => {
    const partes = partesDoCanal([
      'collaborators',
      'business-hours',
      'trazer-conversas',
    ]);

    expect(partes.map(({ chave }) => chave)).toEqual([
      VISAO_GERAL,
      'quem-atende',
      'trazer-conversas',
      'horario',
    ]);
    expect(partes[2].frase).toBe('FRASE');
  });

  it('opens the right part from a part name or an old tab key', () => {
    const partes = partesDoCanal(['connection', 'collaborators', 'ligacoes']);

    expect(parteDoEndereco(partes, 'ligacoes')).toBe('ligacoes');
    expect(parteDoEndereco(partes, 'collaborators')).toBe('quem-atende');
    expect(parteDoEndereco(partes, 'connection')).toBe(VISAO_GERAL);
  });

  // #3748: na coexistência não há a parte Ligações; o link antigo dela abre Depois de 24 horas.
  it('opens Depois de 24 horas from an old calls address when the channel has no Ligações part', () => {
    const coexistencia = partesDoCanal(['connection', 'whatsapp-api']);
    expect(parteDoEndereco(coexistencia, 'calls-configuration')).toBe(
      'depois-de-24-horas'
    );
    expect(parteDoEndereco(coexistencia, 'ligacoes')).toBe(
      'depois-de-24-horas'
    );

    const cloudDireto = partesDoCanal(['connection', 'calls-configuration']);
    expect(parteDoEndereco(cloudDireto, 'calls-configuration')).toBe(
      'ligacoes'
    );
    expect(parteDoEndereco(cloudDireto, 'whatsapp-api')).toBe(VISAO_GERAL);
  });

  it('falls back to the Overview for an empty or unknown address', () => {
    const partes = partesDoCanal(['collaborators']);

    expect(parteDoEndereco(partes, undefined)).toBe(VISAO_GERAL);
    expect(parteDoEndereco(partes, 'no-seu-site')).toBe(VISAO_GERAL);
  });
});
