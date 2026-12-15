// #3910 — o endereço do site, do jeito que a pessoa escreve: vale o domínio, sem www; o que não é site volta com o
// problema, para a tela dizer o que escrever.
import {
  lerEndereco,
  siteDoEndereco,
  vistoNoMesmoSite,
} from '../enderecoDoSite';

describe('lerEndereco', () => {
  it.each([
    ['lojaexemplo.com.br', 'lojaexemplo.com.br', 'https://lojaexemplo.com.br'],
    [
      'www.lojaexemplo.com.br',
      'lojaexemplo.com.br',
      'https://www.lojaexemplo.com.br',
    ],
    [
      '  https://LojaExemplo.com.br/produtos?x=1 ',
      'lojaexemplo.com.br',
      'https://lojaexemplo.com.br',
    ],
    ['http://loja.exemplo.com', 'loja.exemplo.com', 'http://loja.exemplo.com'],
  ])('lê %s', (texto, site, url) => {
    expect(lerEndereco(texto)).toEqual({ site, url });
  });

  it.each([
    ['', 'VAZIO'],
    ['   ', 'VAZIO'],
    ['loja exemplo', 'INVALIDO'],
    ['lojaexemplo', 'INVALIDO'],
    ['ftp://lojaexemplo.com.br', 'INVALIDO'],
    ['@lojaexemplo', 'REDE_SOCIAL'],
    ['instagram.com/lojaexemplo', 'REDE_SOCIAL'],
    ['https://www.facebook.com/lojaexemplo', 'REDE_SOCIAL'],
    ['loja@gmail.com', 'EMAIL_GRATUITO'],
    ['loja@hotmail.com.br', 'EMAIL_GRATUITO'],
    ['loja@empresa', 'EMAIL_GRATUITO'],
  ])('%s não é um site: %s', (texto, problema) => {
    expect(lerEndereco(texto).problema).toBe(problema);
  });

  it('no e-mail de uma empresa, oferece o domínio dele', () => {
    expect(lerEndereco('Contato@LojaExemplo.com.br')).toEqual({
      problema: 'EMAIL',
      site: 'lojaexemplo.com.br',
    });
  });
});

describe('siteDoEndereco', () => {
  it('tira o www e o caminho, com ou sem https', () => {
    expect(siteDoEndereco('https://www.lojaexemplo.com.br/')).toBe(
      'lojaexemplo.com.br'
    );
    expect(siteDoEndereco('lojaexemplo.com.br')).toBe('lojaexemplo.com.br');
    expect(siteDoEndereco('')).toBe('');
    expect(siteDoEndereco(null)).toBe('');
  });
});

describe('o e-mail de uma rede social', () => {
  it('não vira oferta de site: só pede o endereço', () => {
    expect(lerEndereco('contato@instagram.com')).toEqual({
      problema: 'EMAIL_GRATUITO',
    });
  });
});

describe('vistoNoMesmoSite', () => {
  const caixa = origem => ({
    website_url: 'https://www.lojaexemplo.com.br',
    site_last_seen_at: Math.floor(Date.now() / 1000),
    site_last_seen_origin: origem,
  });

  it('o mesmo site, com ou sem www, e uma parte dele contam; outro domínio não', () => {
    expect(vistoNoMesmoSite(caixa('https://lojaexemplo.com.br'))).toBe(true);
    expect(vistoNoMesmoSite(caixa('https://loja.lojaexemplo.com.br'))).toBe(
      true
    );
    expect(vistoNoMesmoSite(caixa('https://outralojaexemplo.com.br'))).toBe(
      false
    );
    expect(vistoNoMesmoSite(caixa('https://loja-teste.com.br'))).toBe(false);
  });
});
