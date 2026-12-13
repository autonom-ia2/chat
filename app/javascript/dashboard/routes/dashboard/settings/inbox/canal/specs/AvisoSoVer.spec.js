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

  // #3850: com o cartão do topo dizendo a quem pedir, o "Escrever para…" vai para o cartão; aqui fica só a frase.
  it('sem quem, não repete o "Escrever para…"', () => {
    const wrapper = mount(AvisoSoVer, {
      props: {
        quemMuda: 'Ana Souza',
        pedido: { nome: 'Ana', endereco: 'mailto:ana@exemplo.test' },
        semQuem: true,
      },
      global: { mocks: { $t: chave => chave } },
    });
    expect(wrapper.find('[data-pedir-ao-admin]').exists()).toBe(false);
    expect(wrapper.text()).toContain(
      'CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.TITULO'
    );
    expect(wrapper.text()).not.toContain('SO_VER.QUEM');
  });

  // #3850: a frase de quem muda vem depois de um espaço ("…não mudar. Para mudar algo…").
  it('separa a frase de quem muda do título com um espaço', () => {
    const wrapper = mount(AvisoSoVer, {
      props: { quemMuda: 'Ana Souza' },
      global: { mocks: { $t: chave => chave } },
    });
    expect(wrapper.get('p').text()).toBe(
      'CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.TITULO CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.QUEM'
    );
  });
});
