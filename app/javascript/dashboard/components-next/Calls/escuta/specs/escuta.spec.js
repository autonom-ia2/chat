// #3890 — o que a faixa "Em ligação agora" e o player decidem.
import {
  ACAO_DA_LINHA,
  BARRAS,
  acaoDaLinha,
  alturaDaBarra,
  comNivel,
  listaDeNomes,
  outrosOuvintes,
  tempoDecorrido,
} from '../escuta';

describe('escuta (#3890)', () => {
  it('a linha diz o que dá para fazer: ouvir, já ouvindo, sem recurso, lotada ou a sua ligação primeiro', () => {
    const linha = { id: 7, ouvir: 'pode' };

    expect(acaoDaLinha(linha, {})).toBe(ACAO_DA_LINHA.OUVIR);
    expect(acaoDaLinha(linha, { ouvindoId: 7 })).toBe(ACAO_DA_LINHA.OUVINDO);
    expect(acaoDaLinha({ ...linha, ouvir: 'sem_recurso' }, {})).toBe(
      ACAO_DA_LINHA.SEM_RECURSO
    );
    expect(acaoDaLinha({ ...linha, ouvir: 'lotada' }, {})).toBe(
      ACAO_DA_LINHA.LOTADA
    );
    expect(acaoDaLinha(linha, { emLigacao: true })).toBe(
      ACAO_DA_LINHA.VOCE_EM_LIGACAO
    );
    // A que a pessoa já ouve continua "ouvindo", mesmo lotada (ela é um dos 3).
    expect(acaoDaLinha({ ...linha, ouvir: 'lotada' }, { ouvindoId: 7 })).toBe(
      ACAO_DA_LINHA.OUVINDO
    );
  });

  it('lotada com a própria pessoa entre os ouvintes (em outra janela): o Ouvir traz o som para cá', () => {
    const lotada = {
      id: 7,
      ouvir: 'lotada',
      ouvintes: [{ userId: 5, nome: 'Eu' }],
    };
    expect(acaoDaLinha(lotada, { eu: 5 })).toBe(ACAO_DA_LINHA.OUVIR);
    expect(acaoDaLinha(lotada, { eu: 6 })).toBe(ACAO_DA_LINHA.LOTADA);
  });

  it('junta os nomes no idioma do painel', () => {
    expect(listaDeNomes(['Marina'], 'pt_BR')).toBe('Marina');
    expect(listaDeNomes(['Marina', 'Pedro'], 'pt_BR')).toBe('Marina e Pedro');
    expect(listaDeNomes(['Marina', 'Pedro', 'Carla'], 'en')).toBe(
      'Marina, Pedro, and Carla'
    );
  });

  it('quem vê a lista de ouvintes não aparece nela', () => {
    const ouvintes = [
      { userId: 1, nome: 'Marina' },
      { userId: 2, nome: 'Pedro' },
    ];
    expect(outrosOuvintes(ouvintes, 1)).toEqual(['Pedro']);
    expect(outrosOuvintes(undefined, 1)).toEqual([]);
  });

  it('conta o tempo em m:ss, e em h:mm:ss passando de uma hora', () => {
    expect(tempoDecorrido(0)).toBe('0:00');
    expect(tempoDecorrido(125.9)).toBe('2:05');
    expect(tempoDecorrido(3725)).toBe('1:02:05');
    expect(tempoDecorrido(-3)).toBe('0:00');
  });

  it('o medidor guarda as últimas barras e põe a altura em classe', () => {
    let historico = Array(BARRAS).fill(0);
    historico = comNivel(historico, 1);
    expect(historico).toHaveLength(BARRAS);
    expect(historico.at(-1)).toBe(1);
    expect(alturaDaBarra(0)).toBe('h-1');
    expect(alturaDaBarra(1)).toBe('h-6');
    expect(alturaDaBarra(5)).toBe('h-6');
  });
});
