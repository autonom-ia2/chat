import { h, KeepAlive, nextTick, ref } from 'vue';
import { mount, flushPromises, enableAutoUnmount } from '@vue/test-utils';
import { useConsultaNaTela } from '../useConsultaNaTela';

// #3911 — uma consulta de cada vez, e só na tela que a pessoa está vendo. As configurações guardam as telas abertas
// (keep-alive pelo endereço), e cada uma guardada monta a etapa atual também.

enableAutoUnmount(afterEach);

const consultar = vi.fn();
const Consulta = {
  setup() {
    useConsultaNaTela(consultar, { intervalo: () => 1000 });
    return () => h('i');
  },
};

describe('useConsultaNaTela', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    consultar.mockReset();
    consultar.mockResolvedValue();
  });
  afterEach(() => {
    vi.useRealTimers();
  });

  it('voltar à aba com uma consulta no ar não dispara outra: a próxima espera a resposta', async () => {
    let responder;
    consultar.mockReturnValueOnce(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    mount(Consulta);
    document.dispatchEvent(new Event('visibilitychange'));
    await vi.advanceTimersByTimeAsync(5000);
    expect(consultar).toHaveBeenCalledTimes(1);
    responder();
    await flushPromises();
    await vi.advanceTimersByTimeAsync(1000);
    expect(consultar).toHaveBeenCalledTimes(2);
  });

  it('a consulta que falha não para as seguintes', async () => {
    consultar.mockRejectedValueOnce(new Error('rede'));
    mount(Consulta);
    await flushPromises();
    await vi.advanceTimersByTimeAsync(1000);
    expect(consultar).toHaveBeenCalledTimes(2);
  });

  it('três telas guardadas com a mesma etapa: só a que está à vista consulta', async () => {
    const etapa = ref('');
    const endereco = ref('agents');
    // Cada endereço guarda a sua moldura, e a moldura mostra a etapa atual (como o router-view de dentro).
    const Moldura = { setup: () => () => (etapa.value ? h(Consulta) : null) };
    mount({
      render: () => h(KeepAlive, () => h(Moldura, { key: endereco.value })),
    });
    endereco.value = 'quem-atende';
    await nextTick();
    endereco.value = 'pronto';
    await nextTick();
    etapa.value = 'pronto';
    await flushPromises();
    expect(consultar).toHaveBeenCalledTimes(1);
    await vi.advanceTimersByTimeAsync(3000);
    expect(consultar).toHaveBeenCalledTimes(4);

    // Outra tela guardada volta para a frente: ela assume, e a de antes para.
    endereco.value = 'quem-atende';
    await flushPromises();
    expect(consultar).toHaveBeenCalledTimes(5);
    await vi.advanceTimersByTimeAsync(2000);
    expect(consultar).toHaveBeenCalledTimes(7);
  });

  it('aberta com a aba escondida: faz a primeira, que é o ponto de partida, e espera voltar', async () => {
    const visivel = vi
      .spyOn(document, 'visibilityState', 'get')
      .mockReturnValue('hidden');
    mount(Consulta);
    await flushPromises();
    await vi.advanceTimersByTimeAsync(5000);
    expect(consultar).toHaveBeenCalledTimes(1);
    visivel.mockReturnValue('visible');
    document.dispatchEvent(new Event('visibilitychange'));
    await flushPromises();
    expect(consultar).toHaveBeenCalledTimes(2);
    visivel.mockRestore();
  });

  it('voltar para uma tela guardada que já mostra outra etapa não religa a consulta', async () => {
    const etapa = ref('quem-atende');
    const endereco = ref('quem-atende');
    const Moldura = {
      setup: () => () => (etapa.value === 'quem-atende' ? h(Consulta) : null),
    };
    mount({
      render: () => h(KeepAlive, () => h(Moldura, { key: endereco.value })),
    });
    endereco.value = 'pronto';
    await flushPromises();
    // O endereço e a etapa mudam juntos: a guardada volta para a frente no mesmo passo em que a etapa dela sai.
    endereco.value = 'quem-atende';
    etapa.value = 'lista';
    await flushPromises();
    consultar.mockClear();
    await vi.advanceTimersByTimeAsync(10000);
    document.dispatchEvent(new Event('visibilitychange'));
    await flushPromises();
    expect(consultar).not.toHaveBeenCalled();
  });
});
