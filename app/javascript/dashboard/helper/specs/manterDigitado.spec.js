import {
  criarManterDigitado,
  juntarEscolhidos,
  juntarItens,
  separarItens,
} from '../manterDigitado';

describe('manterDigitado', () => {
  it('a primeira cópia vem inteira do servidor', () => {
    const manter = criarManterDigitado();
    expect(manter({ nome: 'Vendas' }, { nome: 'x' }, 1)).toEqual({
      nome: 'Vendas',
    });
  });

  it('mantém o campo que a pessoa mexeu e atualiza os outros', () => {
    const manter = criarManterDigitado();
    manter({ nome: 'Vendas', texto: 'Oi' }, {}, 1);
    const tela = { nome: 'Vendas', texto: 'Oi, tudo' };
    expect(manter({ nome: 'Loja', texto: 'Olá' }, tela, 1)).toEqual({
      nome: 'Loja',
      texto: 'Oi, tudo',
    });
    // De novo: o que ela digitou continua dela.
    expect(
      manter(
        { nome: 'Loja 2', texto: 'Olá!' },
        { nome: 'Loja', texto: 'Oi, tudo' },
        1
      )
    ).toEqual({ nome: 'Loja 2', texto: 'Oi, tudo' });
  });

  it('depois de salvar, o campo volta a acompanhar o servidor', () => {
    const manter = criarManterDigitado();
    manter({ texto: 'Oi' }, {}, 1);
    manter({ texto: 'Oi, tudo' }, { texto: 'Oi, tudo' }, 1);
    expect(manter({ texto: 'Olá' }, { texto: 'Oi, tudo' }, 1)).toEqual({
      texto: 'Olá',
    });
  });

  it('campo vazio de um jeito ou de outro não conta como mexido', () => {
    const manter = criarManterDigitado();
    manter({ texto: null }, {}, 1);
    expect(manter({ texto: 'Olá' }, { texto: '' }, 1)).toEqual({
      texto: 'Olá',
    });
  });

  it('separa e junta os itens na ordem', () => {
    const dias = [{ abre: 9, fecha: 18 }, { abre: null }];
    expect(juntarItens('dias', separarItens('dias', dias))).toEqual(dias);
  });

  it('no mesmo item, só o campo mexido fica', () => {
    const manter = criarManterDigitado();
    const dia = (abre, fecha) => separarItens('dias', [{ abre, fecha }]);
    manter(dia(9, 18), {}, 1);
    expect(juntarItens('dias', manter(dia(9, 16), dia(10, 18), 1))).toEqual([
      { abre: 10, fecha: 16 },
    ]);
  });

  it('junta o que a pessoa marcou e desmarcou com a lista de agora', () => {
    // Ela marcou 4 e tirou 2; por fora saiu o 3 e entrou o 5.
    expect(juntarEscolhidos([1, 2, 3], [1, 3, 4], [1, 2, 5])).toEqual([
      1, 5, 4,
    ]);
  });

  it('outro registro traz tudo de novo', () => {
    const manter = criarManterDigitado();
    manter({ nome: 'Vendas' }, {}, 1);
    expect(manter({ nome: 'Suporte' }, { nome: 'digitado' }, 2)).toEqual({
      nome: 'Suporte',
    });
  });
});
