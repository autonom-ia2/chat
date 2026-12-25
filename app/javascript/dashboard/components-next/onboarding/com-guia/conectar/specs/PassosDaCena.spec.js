import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import en from 'dashboard/i18n/locale/en/onboardingTrail.json';
import pt_BR from 'dashboard/i18n/locale/pt_BR/onboardingTrail.json';
import PassosDaCena from '../PassosDaCena.vue';

const QR = 'ONBOARDING_TRAIL.COM_GUIA.CONECTAR.QR';
const passo2 = locale => {
  const i18n = createI18n({
    legacy: false,
    locale,
    fallbackLocale: 'en',
    missingWarn: false,
    fallbackWarn: false,
    messages: { en, pt_BR, es: {} },
  });
  const wrapper = mount(PassosDaCena, {
    props: { passos: [1, 2, 3].map(n => `${QR}.PASSO_${n}`) },
    global: { plugins: [i18n] },
  });
  return wrapper.findAll('li')[1].text();
};

describe('PassosDaCena', () => {
  it('ensina o caminho no Android e no iPhone', () => {
    expect(passo2('pt_BR')).toContain(
      'Toque nos três pontinhos ⋮ (Android) ou em Configurações (iPhone), depois em Aparelhos conectados'
    );
  });

  it('painel em idioma sem estes textos: a frase vem inteira em inglês', () => {
    expect(passo2('es')).toContain(
      'Tap the three dots ⋮ (Android) or Settings (iPhone), then Linked devices'
    );
  });
});
