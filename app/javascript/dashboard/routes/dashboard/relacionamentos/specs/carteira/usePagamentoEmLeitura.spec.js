import { effectScope, nextTick, ref } from 'vue';
import {
  DE_QUANTO_EM_QUANTO,
  VOLTAS,
  usePagamentoEmLeitura,
} from '../../carteira/usePagamentoEmLeitura';

// A gaveta espera o pagamento que está sendo lido na apólice (#4146): pergunta
// de tempos em tempos e troca só o que veio da leitura.
const LENDO = {
  id: 7,
  bem: 'Carro Exemplo',
  pagamento: null,
  corretorNaApolice: null,
  lendoPagamento: true,
};
const LIDO = {
  ...LENDO,
  bem: 'Outro nome, corrigido por outra pessoa',
  pagamento: { quantidade: 10 },
  corretorNaApolice: { nome: 'Corretora Exemplo', susep: null },
  lendoPagamento: false,
};

let escopo;
let id;
let seguro;
let fonte;
let chegou;
const volta = (quantas = 1) =>
  vi.advanceTimersByTimeAsync(DE_QUANTO_EM_QUANTO * quantas);

beforeEach(async () => {
  vi.useFakeTimers();
  id = ref(7);
  seguro = ref(null);
  fonte = { seguro: vi.fn().mockResolvedValue(LENDO) };
  escopo = effectScope();
  escopo.run(() => {
    chegou = usePagamentoEmLeitura(fonte, id, seguro).chegou;
  });
  seguro.value = { ...LENDO };
  await nextTick();
});
afterEach(() => {
  escopo.stop();
  vi.useRealTimers();
});

it('pergunta até chegar, troca só o que veio da leitura e para', async () => {
  await volta();
  expect(seguro.value).toEqual(LENDO);

  fonte.seguro.mockResolvedValue(LIDO);
  await volta();
  expect(seguro.value).toEqual({ ...LIDO, bem: LENDO.bem });
  expect(chegou.value).toBe(true);

  await volta(5);
  expect(fonte.seguro).toHaveBeenCalledTimes(2);
});

it('a conexão que cai no meio não para a espera', async () => {
  fonte.seguro.mockRejectedValueOnce(new Error('caiu'));
  await volta();
  fonte.seguro.mockResolvedValue(LIDO);
  await volta();
  expect(seguro.value.pagamento).toEqual(LIDO.pagamento);
});

it('se não chega no prazo, para de dizer que está lendo', async () => {
  await volta(VOLTAS + 5);
  expect(fonte.seguro).toHaveBeenCalledTimes(VOLTAS);
  expect(seguro.value).toEqual({ ...LENDO, lendoPagamento: false });
  expect(chegou.value).toBe(false);
});

it('a resposta de um seguro não entra no outro, e fechar para de perguntar', async () => {
  let responder;
  fonte.seguro.mockReturnValueOnce(
    new Promise(resolve => {
      responder = resolve;
    })
  );
  await volta();
  id.value = 8;
  seguro.value = { ...LENDO, id: 8, lendoPagamento: false };
  await nextTick();
  responder(LIDO);
  await volta(3);
  expect(seguro.value).toEqual({ ...LENDO, id: 8, lendoPagamento: false });
  expect(fonte.seguro).toHaveBeenCalledTimes(1);

  id.value = 7;
  seguro.value = { ...LENDO };
  await nextTick();
  id.value = null;
  await nextTick();
  await volta(3);
  expect(fonte.seguro).toHaveBeenCalledTimes(1);
});
