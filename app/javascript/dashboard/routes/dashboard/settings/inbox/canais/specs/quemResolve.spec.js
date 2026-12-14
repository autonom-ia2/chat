import { quemResolve } from '../quemResolve';

// #3794 — o mesmo nome no topo da tela do canal e na lista de canais.
const t = (chave, valores) => `${chave}:${valores.nomes}+${valores.mais}`;
const admin = (id, nome) => ({
  id,
  role: 'administrator',
  available_name: nome,
});

describe('quemResolve', () => {
  it('lista os administradores, menos quem olha', () => {
    const agentes = [
      admin(1, 'Ana'),
      admin(2, 'Bruno'),
      { id: 3, role: 'agent', name: 'Caio' },
    ];

    expect(quemResolve({ agentes, eu: 2, idioma: 'pt-BR', t })).toBe('Ana');
    expect(quemResolve({ agentes, eu: 9, idioma: 'pt-BR', t })).toBe(
      'Ana ou Bruno'
    );
  });

  it('passando de três, junta o resto em "ou mais"', () => {
    const agentes = [1, 2, 3, 4, 5].map(id => admin(id, `P${id}`));

    expect(quemResolve({ agentes, eu: 9, idioma: 'pt-BR', t })).toBe(
      'CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.E_MAIS:P1, P2 ou P3+2'
    );
  });

  it('sem administrador, vazio', () => {
    expect(quemResolve({ agentes: undefined, eu: 1, idioma: 'pt-BR', t })).toBe(
      ''
    );
  });
});
