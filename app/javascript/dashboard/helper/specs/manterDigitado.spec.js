import {
  criarManterDigitado,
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
    expect(juntarItens('dias', separarItens('dias', ['seg', 'ter']))).toEqual([
      'seg',
      'ter',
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
