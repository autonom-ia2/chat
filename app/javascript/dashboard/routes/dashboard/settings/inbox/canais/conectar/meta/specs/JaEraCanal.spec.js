import { mount } from '@vue/test-utils';
import JaEraCanal from '../JaEraCanal.vue';
import { INSTAGRAM, criarLoja, global } from './apoio';

// #3911 (S2) — a volta do Instagram de um perfil que já era canal daqui: o aviso diz que nada foi duplicado e leva às
// diz que as conversas continuam; "Entendi" fecha o aviso.

vi.mock('vue-i18n', async () => {
  const apoio = await import('./apoio');
  return {
    useI18n: () => ({ t: apoio.traduzir, locale: { value: 'pt_BR' } }),
    I18nT: apoio.I18nT,
  };
});

describe('JaEraCanal', () => {
  it('diz que o perfil já estava aqui, que nada foi duplicado, e fecha no Entendi', async () => {
    const wrapper = mount(JaEraCanal, {
      props: { caixa: INSTAGRAM },
      global: global(criarLoja({})),
    });
    const texto = wrapper.text();
    expect(texto).toContain('Este Instagram já estava aqui');
    expect(texto).toContain('Refizemos a conexão do @lojaexemplo.');
    expect(texto).toContain('Nada foi duplicado');
    expect(wrapper.find('[data-ver-conversas]').exists()).toBe(false);
    await wrapper.find('[data-entendi]').trigger('click');
    expect(wrapper.emitted('entendi')).toHaveLength(1);
  });
});
