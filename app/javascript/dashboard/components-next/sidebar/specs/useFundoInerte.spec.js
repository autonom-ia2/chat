import { mount } from '@vue/test-utils';
import { defineComponent, h, nextTick, ref } from 'vue';
import { useFundoInerte } from '../useFundoInerte';

// #3856: a ordem conta. O ForkSidebarNav guarda quem abriu a gaveta (o botão do menu, que mora no fundo) e devolve
// o foco a ele ao fechar. Se o fundo ficasse `inert` antes de guardar, ou continuasse `inert` na hora de devolver,
// o foco se perdia.
describe('useFundoInerte', () => {
  let wrapper;
  let fundo;
  let botao;
  let ligacao;

  // O layout do Dashboard.vue: a gaveta e, ao lado, o <main> com a camada da página e, fora dela, a ligação.
  const montar = ({ aberta = false } = {}) => {
    const modal = ref(aberta);
    const gaveta = ref(null);
    wrapper = mount(
      defineComponent({
        setup() {
          useFundoInerte(gaveta, modal);
          return () =>
            h('div', [
              h('aside', { ref: gaveta }),
              h('main', [
                h('div', { 'data-fundo-da-gaveta': '' }, [h('button')]),
                h('button', { id: 'atender' }),
              ]),
            ]);
        },
      }),
      { attachTo: document.body }
    );
    fundo = wrapper.find('[data-fundo-da-gaveta]').element;
    botao = fundo.querySelector('button');
    ligacao = wrapper.find('#atender').element;
    return modal;
  };

  afterEach(() => wrapper?.unmount());

  it('abrir: o foco ainda está no botão quando o fundo fica inert, depois da renderização', async () => {
    const modal = montar();
    botao.focus();
    modal.value = true;
    expect(fundo.hasAttribute('inert')).toBe(false);
    expect(document.activeElement).toBe(botao);
    await nextTick();
    expect(fundo.hasAttribute('inert')).toBe(true);
    expect(ligacao.closest('[inert]')).toBe(null);
  });

  it('fechar: solta o fundo na mesma hora, antes de o foco voltar ao botão', async () => {
    const modal = montar();
    modal.value = true;
    await nextTick();
    expect(fundo.hasAttribute('inert')).toBe(true);
    modal.value = false;
    expect(fundo.hasAttribute('inert')).toBe(false);
  });

  it('montar com a gaveta já aberta prende o fundo', () => {
    montar({ aberta: true });
    expect(fundo.hasAttribute('inert')).toBe(true);
  });

  it('abrir e fechar no mesmo instante não deixa o fundo preso', async () => {
    const modal = montar();
    modal.value = true;
    modal.value = false;
    await nextTick();
    expect(fundo.hasAttribute('inert')).toBe(false);
  });

  it('fechar e reabrir no mesmo instante deixa o fundo inert', async () => {
    const modal = montar({ aberta: true });
    modal.value = false;
    modal.value = true;
    await nextTick();
    expect(fundo.hasAttribute('inert')).toBe(true);
  });

  it('desmontar com a gaveta aberta solta o fundo', () => {
    montar({ aberta: true });
    const camada = fundo;
    wrapper.unmount();
    wrapper = null;
    expect(camada.hasAttribute('inert')).toBe(false);
  });
});
