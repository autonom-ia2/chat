import { criarFalaPorFrase, FRASES_AO_VIVO, paraFalar } from '../falaPorFrase';

const INTEIRO =
  'Você tem 12 conversas abertas. Três delas esperam você há mais de um dia. Quer que eu abra a lista?';

describe('falaPorFrase', () => {
  let fala;

  // O texto chega aos poucos, letra por letra, como o pior caso do cabo.
  const escrever = texto =>
    [...texto].flatMap((_, i) => fala.andar(texto.slice(0, i + 1)));

  beforeEach(() => {
    fala = criarFalaPorFrase();
  });

  it('fala cada frase uma vez, só depois de completa', () => {
    expect(fala.andar('Você tem 12 conversas abertas')).toEqual([]);
    expect(fala.comecou()).toBe(false);
    expect(escrever(INTEIRO)).toEqual([
      'Você tem 12 conversas abertas.',
      'Três delas esperam você há mais de um dia.',
    ]);
    expect(fala.terminar(INTEIRO)).toEqual({
      resto: 'Quer que eu abra a lista?',
    });
  });

  it('não corta número nem solta frase de uma palavra só', () => {
    const texto = 'Sim. O total é R$ 1.234,56 neste mês. Subiu bastante agora.';
    expect(escrever(texto)).toEqual(['Sim. O total é R$ 1.234,56 neste mês.']);
  });

  it('nunca diz um endereço, nem pela metade', () => {
    const texto =
      'Abra o [seu funil](https://exemplo.com/a?b=1&c=2) para ver tudo. O manual está em https://exemplo.com/manual?x=1 também. Pronto por aqui.';
    const falado = [...escrever(texto), fala.terminar(texto).resto].join(' ');

    expect(falado).toContain('Abra o seu funil para ver tudo.');
    expect(falado).toContain('link na tela');
    expect(falado).not.toContain('http');
    expect(falado).not.toContain('exemplo');
    expect(paraFalar('[https://a.com/b](https://a.com/b)')).toBe(
      'link na tela'
    );
  });

  it('tira os sinais do Markdown e o marcador do gráfico', () => {
    expect(
      paraFalar('## Resumo\n\n- **Ana**: 12\n- Beto: `8`\n\n[grafico:1]')
    ).toBe('Resumo\nAna: 12\n\nBeto: 8');
  });

  it('depois das primeiras frases, guarda o resto para o fim', () => {
    const frases = [1, 2, 3, 4, 5].map(n => `Esta é a frase de número ${n}.`);
    const texto = frases.join(' ');

    expect(escrever(texto)).toEqual(frases.slice(0, FRASES_AO_VIVO));
    expect(fala.terminar(texto).resto).toBe(
      frases.slice(FRASES_AO_VIVO).join(' ')
    );
  });

  it('na rodada que recomeça igual, não repete o que já disse', () => {
    escrever(INTEIRO);
    expect(escrever(INTEIRO)).toEqual([]);
  });

  it('corrige quando o texto final mudou o que ela ouviu', () => {
    escrever(INTEIRO);
    const final = INTEIRO.replace('12', '14');
    expect(fala.andar(final)).toEqual([]);
    expect(fala.terminar(final)).toEqual({ correcao: final });
  });

  it('não corrige quando só a formatação mudou', () => {
    escrever(INTEIRO);
    expect(fala.terminar(`**${INTEIRO.replace('. ', '.**\n\n')}`)).toEqual({
      resto: 'Quer que eu abra a lista?',
    });
  });

  it('corrige o valor que mudou só na pontuação', () => {
    fala.andar('O consórcio custa R$ 1.500 por mês. Quer que eu mande?');
    expect(
      fala.terminar('O consórcio custa R$ 15,00 por mês. Quer que eu mande?')
        .correcao
    ).toContain('R$ 15,00');
  });
});
