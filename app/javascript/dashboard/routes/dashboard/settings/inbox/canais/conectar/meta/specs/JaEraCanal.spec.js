import { mount } from '@vue/test-utils';
import JaEraCanal from '../JaEraCanal.vue';
import { INSTAGRAM, criarLoja, destino, global } from './apoio';

// #3911 (S2) — a volta do Instagram de um perfil que já era canal daqui: o aviso diz que nada foi duplicado e leva às
// conversas.

vi.mock('vue-i18n', async () => {
  const apoio = await import('./apoio');
  return {
    useI18n: () => ({ t: apoio.traduzir, locale: { value: 'pt_BR' } }),
    I18nT: apoio.I18nT,
  };
});
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: '7' }, query: {} }),
}));

describe('JaEraCanal', () => {
  it('diz que o perfil já era canal, que nada foi duplicado, e leva às conversas', () => {
    const wrapper = mount(JaEraCanal, {
      props: { caixa: INSTAGRAM },
      global: global(criarLoja({})),
    });
    const texto = wrapper.text();
    expect(texto).toContain('Este Instagram já era um canal daqui');
    expect(texto).toContain('O @lojaexemplo já atendia por este canal.');
    expect(texto).toContain('Nada foi duplicado');
    expect(destino(wrapper.find('[data-ver-conversas]'))).toEqual({
      name: 'inbox_dashboard',
      params: { accountId: '7', inbox_id: 61 },
    });
  });
});
