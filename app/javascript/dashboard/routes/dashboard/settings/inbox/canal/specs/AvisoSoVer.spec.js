import { mount } from '@vue/test-utils';
import { h } from 'vue';
import AvisoSoVer from '../AvisoSoVer.vue';

// #3669: o aviso de quem só vê fica dentro do fieldset travado das partes. O "Escrever para…" é um link, e o fieldset
// só desliga campos e botões: é por ele que quem só vê chega a quem muda.
describe('AvisoSoVer (#3669)', () => {
  it('dentro de um fieldset travado, o "Escrever para…" continua um link que funciona', () => {
    const wrapper = mount(
      {
        render: () =>
          h('fieldset', { disabled: true }, [
            h(AvisoSoVer, {
              quemMuda: 'Ana Souza',
              pedido: {
                nome: 'Ana Souza',
                endereco: 'mailto:ana@exemplo.test',
              },
            }),
          ]),
      },
      { global: { mocks: { $t: chave => chave } } }
    );
    const link = wrapper.find('[data-pedir-ao-admin]');
    expect(link.element.tagName).toBe('A');
    expect(link.attributes('href')).toBe('mailto:ana@exemplo.test');
    expect(link.element.matches(':disabled')).toBe(false);
  });
});
