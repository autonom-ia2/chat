// #3419 — quando acaba o bloqueio que o WhatsApp pôs no número, no fuso da conta.
import { createI18n } from 'vue-i18n';
import ptCanal from 'dashboard/i18n/locale/pt_BR/conversaCanal.json';
import enCanal from 'dashboard/i18n/locale/en/conversaCanal.json';
import { quandoVolta } from '../faixa-whatsapp/quandoVolta';

const FUSO = 'America/Sao_Paulo';
const em = texto => new Date(`${texto}-03:00`).getTime();
const AGORA = em('2026-12-03T09:20:00');

const frase = (quando, { locale = 'pt_BR', fuso = FUSO } = {}) => {
  const i18n = createI18n({
    legacy: false,
    locale,
    messages: { pt_BR: ptCanal, en: enCanal },
  });
  return quandoVolta(em(quando) / 1000, {
    fuso,
    locale,
    t: i18n.global.t,
    agora: AGORA,
  });
};

describe('quandoVolta', () => {
  it.each([
    ['2026-12-03T18:30:00', 'hoje, às 18h30'],
    ['2026-12-04T09:00:00', 'amanhã, às 9h00'],
    ['2026-12-02T15:00:00', 'ontem, às 15h00'],
    ['2026-12-12T09:00:00', 'sábado, 12 de dezembro, às 9h00'],
  ])('%s: %s', (quando, esperado) => {
    expect(frase(quando)).toBe(esperado);
  });

  it('em inglês', () => {
    expect(frase('2026-12-12T09:00:00', { locale: 'en' })).toContain(
      'Saturday, December 12'
    );
  });

  it('o dia é o do fuso da conta, não o do aparelho', () => {
    // 23h30 do dia 3 em São Paulo já é 2h30 do dia 4 em Lisboa.
    expect(frase('2026-12-03T23:30:00')).toBe('hoje, às 23h30');
    expect(frase('2026-12-03T23:30:00', { fuso: 'Europe/Lisbon' })).toBe(
      'amanhã, às 2h30'
    );
  });

  it('sem prazo, sem frase', () => {
    expect(quandoVolta(null, { fuso: FUSO, locale: 'pt_BR', t: k => k })).toBe(
      ''
    );
  });
});
