import {
  arquivoGrande,
  comoOArquivoChega,
  enderecoDoLink,
  longoParaBotao,
  temLinkNoTexto,
} from '../caminhoDoPrivado';

const MB = 1024 * 1024;

describe('caminhoDoPrivado (#3306)', () => {
  it.each([
    ['studioacme.com.br/catalogo', 'https://studioacme.com.br/catalogo'],
    [' http://loja.com ', 'http://loja.com/'],
    ['data:text/html,oi', null],
    ['ftp://loja.com', null],
    ['loja', null],
    ['loja .com', null],
    ['', null],
    [`loja.com/${'a'.repeat(2000)}`, null],
  ])('o link "%s"', (texto, esperado) => {
    expect(enderecoDoLink(texto)).toBe(esperado);
  });

  it.each([
    ['image/png', 2, 'image'],
    ['image/jpeg', 9, 'button'],
    ['video/mp4', 20, 'video'],
    ['audio/aac', 3, 'audio'],
    ['application/pdf', 1, 'button'],
    ['application/pdf', 30, 'button'],
    ['application/zip', 1, 'button'],
  ])('%s de %s MB chega como %s', (type, megas, esperado) => {
    const arquivo = { type, size: megas * MB };
    expect(comoOArquivoChega(arquivo, false)).toBe(esperado);
    // O primeiro privado é uma mensagem só: o arquivo vai no botão.
    expect(comoOArquivoChega(arquivo, true)).toBe('button');
  });

  it.each([
    ['Peça por aqui: https://exemplo.com.br', true],
    ['Oi!\nwww.exemplo.com.br', true],
    ['HTTP://exemplo.com', true],
    ['Te mando o link já já', false],
    ['', false],
  ])('o link escrito na mensagem "%s": %s', (texto, esperado) => {
    expect(temLinkNoTexto(texto)).toBe(esperado);
  });

  it('os limites: 40 MB no arquivo e 640 letras na mensagem com botão', () => {
    expect(arquivoGrande({ size: 40 * MB })).toBe(false);
    expect(arquivoGrande({ size: 40 * MB + 1 })).toBe(true);
    expect(longoParaBotao('😊'.repeat(640))).toBe(false);
    expect(longoParaBotao('a'.repeat(641))).toBe(true);
  });
});
