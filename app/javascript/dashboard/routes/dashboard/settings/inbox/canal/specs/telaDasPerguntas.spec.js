import {
  TELAS,
  comprida,
  emQuatroCampos,
  estaNoInstagram,
  perguntasDaTela,
  preenchidas,
  telaDasPerguntas,
} from '../trazer/telaDasPerguntas';

const DADOS = {
  estado: 'rascunho',
  no_instagram: [],
  daqui: ['Minha?'],
  sugestao: [],
  recusas: 0,
};
const tela = (dados = {}, leitura = 'ok', caiu = false) =>
  telaDasPerguntas({ dados: { ...DADOS, ...dados }, leitura, caiu });

// #4012: qual tela aparece em cada situação.
describe('telaDasPerguntas', () => {
  it.each([
    [{}, '', TELAS.LENDO],
    [{}, 'ok', TELAS.SUGESTAO],
    [{ no_instagram: ['Dele?'] }, 'ok', TELAS.JA_TEM],
    // Sem ler, quem nunca publicou não vê o botão de mostrar; o que já é nosso continua à vista.
    [{}, 'falhou', TELAS.NAO_LEU],
    [{ estado: 'publicada' }, 'falhou', TELAS.NO_AR],
    [{ estado: 'publicando' }, 'ok', TELAS.PUBLICANDO],
    [{ estado: 'falhou' }, 'ok', TELAS.NAO_ENTROU],
    [{ estado: 'mudou_fora' }, 'ok', TELAS.MUDOU_FORA],
    [{ estado: 'retirada' }, 'ok', TELAS.RETIRADA],
    [{ estado: 'recusada', recusas: 1, sugestao: ['a'] }, 'ok', TELAS.RECUSOU],
    [
      { estado: 'recusada', recusas: 2, sugestao: ['a'] },
      'ok',
      TELAS.RECUSOU_DE_NOVO,
    ],
    // A IA não escreveu as mais curtas: vai direto ao suporte.
    [{ estado: 'recusada', recusas: 1 }, 'ok', TELAS.RECUSOU_DE_NOVO],
    [{ estado: 'publicada' }, 'entrar', TELAS.CAIU],
  ])('%o read %s opens %s', (dados, leitura, esperada) => {
    expect(tela(dados, leitura)).toBe(esperada);
  });

  it('the login that fell wins over everything, and no data means it was not read', () => {
    expect(tela({ estado: 'publicada' }, 'ok', true)).toBe(TELAS.CAIU);
    expect(telaDasPerguntas({ dados: null, leitura: 'falhou' })).toBe(
      TELAS.NAO_LEU
    );
  });

  it('shows the ones on Instagram when they are the ones there', () => {
    const dados = { ...DADOS, no_instagram: ['Dele?'], sugestao: ['Curta?'] };
    expect(perguntasDaTela(TELAS.JA_TEM, dados)).toEqual(['Dele?']);
    expect(perguntasDaTela(TELAS.RECUSOU, dados)).toEqual(['Curta?']);
    expect(perguntasDaTela(TELAS.NO_AR, dados)).toEqual(['Minha?']);
    expect(estaNoInstagram(TELAS.SUGESTAO, dados)).toBe(false);
    expect(estaNoInstagram(TELAS.CAIU, { ...dados, estado: 'publicada' })).toBe(
      true
    );
  });

  it('keeps four fields, drops the blank ones and counts the letters', () => {
    expect(emQuatroCampos(['a'])).toEqual(['a', '', '', '']);
    expect(preenchidas([' a ', '', '  ', 'b'])).toEqual(['a', 'b']);
    expect(comprida('a'.repeat(80))).toBe(false);
    expect(comprida('a'.repeat(81))).toBe(true);
    expect(comprida('a'.repeat(81), ['a'.repeat(81)])).toBe(false);
  });
});
