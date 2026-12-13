import { mount } from '@vue/test-utils';
import { defineComponent, h, nextTick, ref } from 'vue';
import { useFundoInerte } from '../useFundoInerte';

// #3856: a ordem conta. O ForkSidebarNav guarda quem abriu a gaveta (o botão do menu, que mora no fundo) e devolve
// o foco a ele ao fechar. Se o fundo ficasse `inert` antes de guardar, ou continuasse `inert` na hora de devolver,
// o foco se perdia.
describe('useFundoInerte', () => {
  let fundo;
  let botao;
  let wrapper;

  const montar = ({ aberta = false } = {}) => {
    const modal = ref(aberta);
    const gaveta = ref(null);
    wrapper = mount(
      defineComponent({
        setup() {
          useFundoInerte(gaveta, modal);
          return () => h('aside', { ref: gaveta });
        },
      }),
      { attachTo: document.body }
    );
    fundo = document.createElement('div');
    fundo.setAttribute('data-fundo-da-gaveta', '');
    botao = document.createElement('button');
    fundo.append(botao);
    wrapper.element.parentElement.append(fundo);
    return modal;
  };

  afterEach(() => {
    wrapper?.unmount();
    fundo?.remove();
  });

  it('abrir: o foco ainda está no botão quando o fundo fica inert, depois da renderização', async () => {
    const modal = montar();
    botao.focus();
    modal.value = true;
    expect(fundo.hasAttribute('inert')).toBe(false);
    expect(document.activeElement).toBe(botao);
    await nextTick();
    expect(fundo.hasAttribute('inert')).toBe(true);
  });

  it('fechar: solta o fundo na mesma hora, antes de o foco voltar ao botão', async () => {
    const modal = montar({ aberta: true });
    await nextTick();
    expect(fundo.hasAttribute('inert')).toBe(true);
    modal.value = false;
    expect(fundo.hasAttribute('inert')).toBe(false);
  });

  it('abrir e fechar no mesmo instante não deixa o fundo preso', async () => {
    const modal = montar();
    modal.value = true;
    modal.value = false;
    await nextTick();
    expect(fundo.hasAttribute('inert')).toBe(false);
  });

  it('desmontar com a gaveta aberta solta o fundo', async () => {
    montar({ aberta: true });
    await nextTick();
    wrapper.unmount();
    wrapper = null;
    expect(fundo.hasAttribute('inert')).toBe(false);
  });
});
