// #3508 — depois de "Tentar de novo", a tela mostra "fazendo" só até o servidor mandar um
// estado novo do resumo; se ele voltar a "sem crédito" ou "não deu", o caminho volta.
import { flushPromises } from '@vue/test-utils';
import { ref } from 'vue';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import { useResumoPedido } from '../useResumoPedido';

vi.mock('dashboard/api/ligacoesWaha', () => ({
  default: { resumir: vi.fn() },
}));

const preparar = resumo => {
  const gravacao = ref({ resumo, resumoEm: 100 });
  return { gravacao, ...useResumoPedido(() => 9, gravacao) };
};

describe('useResumoPedido', () => {
  beforeEach(() => LigacoesWahaAPI.resumir.mockReset());

  it('pedido aceito: "fazendo" até o servidor mandar o estado seguinte', async () => {
    LigacoesWahaAPI.resumir.mockResolvedValue({});
    const { gravacao, pedido, pedir } = preparar('sem_credito');

    await pedir();
    expect(LigacoesWahaAPI.resumir).toHaveBeenCalledWith(9);
    expect(pedido.value).toBe(true);

    gravacao.value = { resumo: 'sem_credito', resumoEm: 160 };
    expect(pedido.value).toBe(false);
  });

  it('o estado que volta igual (mesmo segundo) depois de outro não reacende o "fazendo"', async () => {
    LigacoesWahaAPI.resumir.mockResolvedValue({});
    const { gravacao, pedido, pedir } = preparar('sem_credito');

    await pedir();
    gravacao.value = { resumo: 'fazendo', resumoEm: 100 };
    gravacao.value = { resumo: 'sem_credito', resumoEm: 100 };

    expect(pedido.value).toBe(false);
  });

  it('o estado que vai e volta igual durante o pedido também não acende o "fazendo"', async () => {
    let terminar;
    LigacoesWahaAPI.resumir.mockReturnValue(
      new Promise(resolve => {
        terminar = resolve;
      })
    );
    const { gravacao, pedido, pedir } = preparar('sem_credito');

    const pedindo = pedir();
    gravacao.value = { resumo: 'fazendo', resumoEm: 100 };
    gravacao.value = { resumo: 'sem_credito', resumoEm: 100 };
    terminar({});
    await pedindo;

    expect(pedido.value).toBe(false);
  });

  it('a resposta que chega antes do fim do pedido também vale', async () => {
    let terminar;
    LigacoesWahaAPI.resumir.mockReturnValue(
      new Promise(resolve => {
        terminar = resolve;
      })
    );
    const { gravacao, pedido, pedir } = preparar('nao_deu');

    const pedindo = pedir();
    gravacao.value = { resumo: 'pronto', resumoEm: 130 };
    terminar({});
    await pedindo;
    await flushPromises();

    expect(pedido.value).toBe(false);
  });

  it('409 (já está sendo feito): mostra "fazendo"; outra falha pede para tocar de novo', async () => {
    LigacoesWahaAPI.resumir.mockRejectedValueOnce({
      response: { status: 409 },
    });
    const comConflito = preparar('nao_deu');
    await comConflito.pedir();
    expect(comConflito.pedido.value).toBe(true);
    expect(comConflito.pedidoFalhou.value).toBe(false);

    LigacoesWahaAPI.resumir.mockRejectedValueOnce(new Error('rede'));
    const semRede = preparar('nao_deu');
    await semRede.pedir();
    expect(semRede.pedido.value).toBe(false);
    expect(semRede.pedidoFalhou.value).toBe(true);
  });
});
