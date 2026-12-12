import { defineComponent, h } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import { PAUSA_MS, useSalvarNaHora } from '../useSalvarNaHora';
import { NOVA_TENTATIVA_MS, useCarga } from '../useCarga';

// #3669 — as duas peças de salvar na hora e carregar, nos casos de corrida que a revisão achou.
const montarCom = usar => {
  let api;
  const wrapper = mount(
    defineComponent({
      setup() {
        api = usar();
        return () => h('div');
      },
    })
  );
  return { wrapper, api: () => api };
};

const promessaAberta = () => {
  let resolver;
  let recusar;
  const promessa = new Promise((ok, falha) => {
    resolver = ok;
    recusar = falha;
  });
  return { promessa, resolver, recusar };
};

describe('useSalvarNaHora', () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => vi.useRealTimers());

  it('voltar para o valor salvo enquanto a outra escolha ainda grava deixa valendo a última escolha', async () => {
    let salvo = 'A';
    const pedidos = [];
    const gravar = vi.fn(valor => {
      const aberta = promessaAberta();
      pedidos.push(aberta);
      return aberta.promessa.then(() => {
        salvo = valor;
      });
    });
    const { api } = montarCom(() =>
      useSalvarNaHora({ gravar, lerAtual: () => salvo })
    );

    api().mudar('B');
    await vi.advanceTimersByTimeAsync(PAUSA_MS);
    expect(gravar).toHaveBeenLastCalledWith('B');

    api().mudar('A');
    await vi.advanceTimersByTimeAsync(PAUSA_MS);
    // B ainda não respondeu: A espera a vez, não é descartado.
    expect(gravar).toHaveBeenCalledTimes(1);

    pedidos[0].resolver();
    await flushPromises();
    expect(gravar).toHaveBeenCalledTimes(2);
    expect(gravar).toHaveBeenLastCalledWith('A');

    pedidos[1].resolver();
    await flushPromises();
    expect(salvo).toBe('A');
  });
});

describe('useCarga', () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => vi.useRealTimers());

  it('a leitura que falha depois de sair da parte não fica tentando de novo', async () => {
    const aberta = promessaAberta();
    const buscar = vi.fn(() => aberta.promessa);
    const { wrapper } = montarCom(() => useCarga(buscar));
    expect(buscar).toHaveBeenCalledTimes(1);

    wrapper.unmount();
    aberta.recusar(new Error('sem internet'));
    await flushPromises();
    await vi.advanceTimersByTimeAsync(NOVA_TENTATIVA_MS * 3);

    expect(buscar).toHaveBeenCalledTimes(1);
  });
});
