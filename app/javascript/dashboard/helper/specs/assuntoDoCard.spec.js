import { assuntoDoCard } from '../assuntoDoCard';

const pessoa = { name: 'Mari', phone_number: '+5511900000001' };

describe('assuntoDoCard', () => {
  it.each([
    'Mari',
    '+5511900000001',
    '+55 11 90000-0001',
    '5511900000001@c.us',
    '5511900000001:12@s.whatsapp.net',
    '777@lid',
    '',
    null,
  ])('%s não é assunto', titulo => {
    expect(assuntoDoCard(titulo, pessoa)).toBe('');
  });

  it.each([
    'Seguro do carro',
    '2 ingressos',
    '+55 11 90000-0002',
    'maria@c.us',
    '@lid',
  ])('%s é assunto', titulo => {
    expect(assuntoDoCard(titulo, pessoa)).toBe(titulo);
  });

  it('sem pessoa, o título vale', () => {
    expect(assuntoDoCard(' Seguro ', undefined)).toBe('Seguro');
  });
});
