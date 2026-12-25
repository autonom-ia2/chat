import { pareceCnpj } from '../pareceCnpj';

describe('pareceCnpj', () => {
  it.each([
    '81.403.412/0001-74',
    '81.403.412/0001-75',
    '81 403 412 0001 7',
    'Vendo pneu, CNPJ 81403412000174',
    '12.ABC.345/01DE-35',
    '12.ABC.345/01DE-36',
    '12 ABC 345 01DE 35',
    '12 ABC 345 barra 01DE traço 35',
    '12 ABC 345 ABCD- 90',
    '1 2 A B C 3 4 5 / 0 1 D E - 3 5',
    'Meu CNPJ é 12 abc 345 01de 35',
  ])('%s: sim', texto => expect(pareceCnpj(texto)).toBe(true));

  it.each([
    undefined,
    '',
    'Vendo pneu aro13',
    'Vendo pneu aro 13 a 22',
    'pneussul.com.br',
    'Me liga: 41 99999-8888',
  ])('%s: não', texto => expect(pareceCnpj(texto)).toBe(false));
});
