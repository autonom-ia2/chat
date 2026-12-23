import { textoProvisorio } from '../textoProvisorio';

describe('textoProvisorio', () => {
  it.each([
    ['Você tem **12 conv', 'Você tem **12 conv**'],
    ['Você tem **', 'Você tem'],
    ['Você tem *', 'Você tem'],
    ['Você tem **12**', 'Você tem **12**'],
    ['Quem é a **Rita ', 'Quem é a **Rita**'],
    ['Use `nome', 'Use `nome`'],
    ['Veja [os rela', 'Veja'],
    ['Veja [os relatórios](/app/acc', 'Veja'],
    ['Veja [os relatórios](/app)', 'Veja [os relatórios](/app)'],
    ['Assim: [gra', 'Assim:'],
    ['Lista:\n-', 'Lista:'],
    ['Lista:\n- Ana\n2.', 'Lista:\n- Ana'],
    ['Lista:\n- Ana', 'Lista:\n- Ana'],
    ['12', '12'],
    ['', ''],
  ])('%j vira %j', (recebido, esperado) => {
    expect(textoProvisorio(recebido)).toBe(esperado);
  });
});
