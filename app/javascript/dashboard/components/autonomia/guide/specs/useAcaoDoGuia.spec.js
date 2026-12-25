import { effectScope, ref } from 'vue';
import { flushPromises } from '@vue/test-utils';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import { useAutonomiaGuideStore } from 'dashboard/store/modules/autonomiaGuide';
import { useAlert } from 'dashboard/composables';
import { useAcaoDoGuia } from '../useAcaoDoGuia';

// #4083 — a internet cai logo depois do toque em "Mandar": a mensagem pode já ter saído, e não pode sair duas vezes.
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: chave => chave }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
let mockConta;
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => {
    mockConta = mockConta || ref(1);
    return mockConta;
  },
}));
vi.mock('dashboard/api/autonomiaGuide', () => ({
  default: { executarAcao: vi.fn(), recusarAcao: vi.fn() },
}));
vi.mock('../contaMudou', () => ({ avisarContaMudou: vi.fn() }));

describe('useAcaoDoGuia, sem saber se a ação foi feita', () => {
  const store = useAutonomiaGuideStore();
  const ACAO = { nome: 'x', dados: {}, descricao: { frase: 'Mandar?' } };
  const FEITA = {
    response: {
      status: 409,
      data: { acao_estado: 'feita', mensagem: 'Mensagem enviada.' },
    },
  };
  const CORRENDO = {
    response: { status: 409, data: { error: 'Isto já está sendo feito.' } },
  };
  const desfecho = (estado, extra = {}) => ({
    response: { status: 409, data: { acao_estado: estado, ...extra } },
  });
  let escopo;
  const aoConfirmar = vi.fn();
  const usar = () => escopo.run(() => useAcaoDoGuia({ aoConfirmar }));
  const internet = ligada =>
    vi.spyOn(navigator, 'onLine', 'get').mockReturnValue(ligada);
  const tocar = (dados = {}) => {
    store.addAssistantMessage({
      content: 'Confira.',
      acao: ACAO,
      pedidoId: 'pedido-1',
      ...dados,
    });
    const item = store.messages[store.messages.length - 1];
    usar().confirmarAcao(item);
    return item;
  };

  beforeEach(() => {
    vi.useFakeTimers();
    escopo = effectScope();
    useAlert.mockReset();
    aoConfirmar.mockReset();
    AutonomiaGuideAPI.executarAcao.mockReset();
    AutonomiaGuideAPI.recusarAcao.mockReset();
    internet(true);
  });
  afterEach(() => {
    escopo.stop();
    mockConta.value = 1;
    store.reset();
    vi.useRealTimers();
    vi.restoreAllMocks();
  });

  it('sem internet, espera ela voltar e manda o mesmo pedido', async () => {
    internet(false);
    AutonomiaGuideAPI.executarAcao
      .mockRejectedValueOnce(new Error('Network Error'))
      .mockRejectedValueOnce(FEITA);
    const item = tocar();
    await vi.advanceTimersByTimeAsync(60000);
    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledTimes(1);
    expect(item.acaoEstado).toBe('executando');

    internet(true);
    window.dispatchEvent(new Event('online'));
    await flushPromises();
    const [[primeiro], [segundo]] = AutonomiaGuideAPI.executarAcao.mock.calls;
    expect(primeiro.pedidoId).toBe('pedido-1');
    expect(primeiro.repeticao).toBeUndefined();
    expect(segundo).toEqual({ ...primeiro, repeticao: true });
    expect(item).toMatchObject({
      acaoEstado: 'feita',
      acaoResultado: 'Mensagem enviada.',
    });
  });

  it('o primeiro envio ainda está rodando: espera o resultado dele', async () => {
    AutonomiaGuideAPI.executarAcao
      .mockRejectedValueOnce(CORRENDO)
      .mockRejectedValueOnce(FEITA);
    const item = tocar();
    expect(item.acaoConferindo).toBe(false);
    await flushPromises();
    // É por este par que a voz diz que está conferindo, e não que falhou.
    expect(item).toMatchObject({
      acaoEstado: 'executando',
      acaoConferindo: true,
    });
    await vi.advanceTimersByTimeAsync(1000);
    expect(item).toMatchObject({ acaoEstado: 'feita', acaoConferindo: false });
  });

  it('o servidor não responde até o fim: diz que não sabe, e nunca que falhou', async () => {
    AutonomiaGuideAPI.executarAcao.mockRejectedValue({
      response: { status: 502 },
    });
    const item = tocar();
    await vi.advanceTimersByTimeAsync(60000);
    expect(item).toMatchObject({
      acaoEstado: 'sem_certeza',
      acaoResultado: 'AUTONOMIA_GUIDE.ACTION.NOT_SURE',
    });
    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledTimes(7);
  });

  it('o servidor disse que falhou: não repete', async () => {
    AutonomiaGuideAPI.executarAcao.mockRejectedValue({
      response: { status: 422, data: { error: 'O canal está desligado.' } },
    });
    const item = tocar();
    await vi.advanceTimersByTimeAsync(60000);
    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledTimes(1);
    expect(item).toMatchObject({
      acaoEstado: 'falhou',
      acaoResultado: 'O canal está desligado.',
    });
  });

  // O limite de 15 s do servidor chega como 500: a ação pode ter sido feita.
  it('o erro 500 não é falha: pergunta de novo e mostra o que o servidor achou', async () => {
    AutonomiaGuideAPI.executarAcao
      .mockRejectedValueOnce({ response: { status: 500 } })
      .mockRejectedValueOnce(FEITA);
    const item = tocar();
    await vi.advanceTimersByTimeAsync(1000);
    expect(item.acaoEstado).toBe('feita');
  });

  // O envio pode ter dado certo: o limite de chamadas ou a sessão vencida na
  // repetição não dizem nada dele.
  it('recusa do caminho na repetição não vira falha', async () => {
    AutonomiaGuideAPI.executarAcao
      .mockRejectedValueOnce(new Error('caiu'))
      .mockRejectedValueOnce({ response: { status: 429, data: 'Retry later' } })
      .mockRejectedValueOnce(FEITA);
    const item = tocar();
    await vi.advanceTimersByTimeAsync(1000);
    expect(item.acaoEstado).toBe('executando');
    await vi.advanceTimersByTimeAsync(2000);
    expect(item.acaoEstado).toBe('feita');
  });

  it('o servidor conferiu e não foi feita: os botões voltam, com a frase', async () => {
    AutonomiaGuideAPI.executarAcao
      .mockRejectedValueOnce(new Error('caiu'))
      .mockRejectedValueOnce(
        desfecho('nao_feita', { error: 'Isto ainda não foi feito.' })
      )
      .mockResolvedValueOnce({ data: { mensagem: 'Pronto.' } });
    const item = tocar();
    await vi.advanceTimersByTimeAsync(1000);
    expect(item).toMatchObject({
      acaoEstado: 'aguardando',
      acaoResultado: 'Isto ainda não foi feito.',
    });

    // O toque novo é um pedido da pessoa, não a repetição da tela.
    await usar().confirmarAcao(item);
    const [terceiro] = AutonomiaGuideAPI.executarAcao.mock.lastCall;
    expect(terceiro.repeticao).toBeUndefined();
    expect(item.acaoEstado).toBe('feita');
  });

  it('recusada em outra aba: fica o "Não", sem perguntar de novo', async () => {
    AutonomiaGuideAPI.executarAcao
      .mockRejectedValueOnce(new Error('caiu'))
      .mockRejectedValueOnce(desfecho('cancelada'));
    const item = tocar();
    await vi.advanceTimersByTimeAsync(1000);
    expect(item.acaoEstado).toBe('cancelada');
    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledTimes(2);
  });

  it('o "Sim" depois do "Não" que se perdeu no caminho vai de novo', async () => {
    AutonomiaGuideAPI.executarAcao
      .mockRejectedValueOnce(new Error('caiu'))
      .mockRejectedValueOnce(desfecho('cancelada'))
      .mockResolvedValueOnce({ data: { mensagem: 'Pronto.' } });
    const item = tocar({ acaoEstado: 'cancelada' });
    await vi.advanceTimersByTimeAsync(3000);
    expect(item.acaoEstado).toBe('feita');
    expect(
      AutonomiaGuideAPI.executarAcao.mock.calls.map(([p]) => !!p.repeticao)
    ).toEqual([false, true, false]);
  });

  // #4085 — a aba atrasada ainda mostra o botão. Nenhum toque nele vale, e ela não espera à toa.
  it('já respondida na conversa: o segundo toque também para na hora', async () => {
    AutonomiaGuideAPI.executarAcao.mockRejectedValue(desfecho('cancelada'));
    const item = tocar({ acaoEstado: 'cancelada' });
    await vi.advanceTimersByTimeAsync(60000);
    expect(item.acaoEstado).toBe('cancelada');
    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledOnce();
  });

  describe('o "Não" quando a pessoa já disse "Sim" em outra aba', () => {
    const recusar = () => {
      store.addAssistantMessage({
        content: 'Confira.',
        acao: ACAO,
        pedidoId: 'pedido-1',
      });
      const item = store.messages[store.messages.length - 1];
      const { recusarAcao, confirmarAcao } = usar();
      recusarAcao(item);
      return { item, confirmarAcao };
    };
    const respostaDoServidor = data =>
      AutonomiaGuideAPI.recusarAcao.mockResolvedValueOnce({ data });

    it('mostra o que foi feito, e não que não foi', async () => {
      respostaDoServidor({ acao_estado: 'feita', mensagem: 'Enviada.' });
      const { item } = recusar();
      expect(item.acaoEstado).toBe('cancelada');
      await flushPromises();
      expect(item.acaoEstado).toBe('feita');
      expect(item.acaoResultado).toBe('Enviada.');
      expect(aoConfirmar).toHaveBeenCalledWith('x');
      expect(AutonomiaGuideAPI.executarAcao).not.toHaveBeenCalled();
    });

    it('ainda sendo feita: confere sozinha, sem nunca executar', async () => {
      respostaDoServidor({ acao_estado: 'executando' });
      respostaDoServidor({ acao_estado: 'feita', mensagem: 'Enviada.' });
      const { item } = recusar();
      await flushPromises();
      expect(item.acaoConferindo).toBe(true);
      await vi.advanceTimersByTimeAsync(1000);
      expect(item.acaoEstado).toBe('feita');
      expect(item.acaoConferindo).toBe(false);
      expect(AutonomiaGuideAPI.executarAcao).not.toHaveBeenCalled();
    });

    it('a outra aba viu que não foi feita: vale o "Não"', async () => {
      respostaDoServidor({ acao_estado: 'executando' });
      respostaDoServidor('');
      const { item } = recusar();
      await vi.advanceTimersByTimeAsync(1000);
      expect(item.acaoEstado).toBe('cancelada');
      expect(item.acaoConferindo).toBe(false);
    });

    it('nem o servidor sabe: mostra onde a pessoa vê', async () => {
      const tela = { route_name: 'labels_list' };
      respostaDoServidor({ acao_estado: 'sem_certeza', tela });
      const { item } = recusar();
      await flushPromises();
      expect(item.acaoEstado).toBe('sem_certeza');
      expect(item.acaoTela).toEqual(tela);
    });

    it('sabendo que começou, um tropeço no caminho não vira "não fiz"', async () => {
      respostaDoServidor({ acao_estado: 'executando' });
      AutonomiaGuideAPI.recusarAcao.mockRejectedValue({
        response: { status: 429 },
      });
      const { item } = recusar();
      await vi.advanceTimersByTimeAsync(60000);
      expect(item.acaoConferindo).toBe(true);
      respostaDoServidor({ acao_estado: 'feita', mensagem: 'Enviada.' });
      await vi.advanceTimersByTimeAsync(15000);
      expect(item.acaoEstado).toBe('feita');
    });

    it('servidor fora do ar por minutos: o "Não" insiste até saber no que deu', async () => {
      AutonomiaGuideAPI.recusarAcao.mockRejectedValue({
        response: { status: 502 },
      });
      const { item } = recusar();
      await vi.advanceTimersByTimeAsync(180000);
      expect(item.acaoEstado).toBe('cancelada');
      respostaDoServidor({ acao_estado: 'feita', mensagem: 'Enviada.' });
      await vi.advanceTimersByTimeAsync(15000);
      expect(item.acaoEstado).toBe('feita');
    });

    it('sem internet, o "Não" chega quando ela volta, e conta o que foi feito', async () => {
      internet(false);
      AutonomiaGuideAPI.recusarAcao.mockRejectedValueOnce(new Error('caiu'));
      respostaDoServidor({ acao_estado: 'feita', mensagem: 'Enviada.' });
      const { item } = recusar();
      await vi.advanceTimersByTimeAsync(60000);
      expect(AutonomiaGuideAPI.recusarAcao).toHaveBeenCalledOnce();
      internet(true);
      window.dispatchEvent(new Event('online'));
      await flushPromises();
      expect(item.acaoEstado).toBe('feita');
    });

    it('a recusa que valeu, ou que o servidor não conhece, continua recusa', async () => {
      respostaDoServidor('');
      const { item } = recusar();
      await flushPromises();
      expect(item.acaoEstado).toBe('cancelada');

      AutonomiaGuideAPI.recusarAcao.mockRejectedValueOnce({
        response: { status: 404 },
      });
      const { item: outro } = recusar();
      await vi.advanceTimersByTimeAsync(60000);
      expect(outro.acaoEstado).toBe('cancelada');
      expect(AutonomiaGuideAPI.recusarAcao).toHaveBeenCalledTimes(2);
    });

    it('a pessoa mudou de ideia antes da resposta: vale o toque dela', async () => {
      respostaDoServidor({ acao_estado: 'executando' });
      AutonomiaGuideAPI.executarAcao.mockReturnValueOnce(new Promise(() => {}));
      const { item, confirmarAcao } = recusar();
      confirmarAcao(item);
      await flushPromises();
      expect(item.acaoEstado).toBe('executando');
    });
  });

  it('nem o servidor sabe: guarda a tela onde a pessoa vê, e conferir não executa', async () => {
    const tela = {
      route_name: 'inbox_conversation',
      params: { conversation_id: '12' },
    };
    AutonomiaGuideAPI.executarAcao
      .mockRejectedValueOnce(desfecho('sem_certeza', { tela }))
      .mockRejectedValueOnce(FEITA);
    const item = tocar();
    await flushPromises();
    expect(item).toMatchObject({ acaoEstado: 'sem_certeza', acaoTela: tela });

    await usar().conferirAcao(item);
    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenLastCalledWith(
      expect.objectContaining({ pedidoId: 'pedido-1', repeticao: true })
    );
    expect(item).toMatchObject({ acaoEstado: 'feita', acaoTela: null });
  });

  it('a ação reaberta no meio do caminho só confere, não manda de novo', async () => {
    AutonomiaGuideAPI.executarAcao.mockRejectedValue(FEITA);
    store.addAssistantMessage({
      content: 'Confira.',
      acao: ACAO,
      pedidoId: 'pedido-1',
      acaoEstado: 'comecou',
    });
    const { conferirAcao } = usar();
    await flushPromises();
    // Quem usa o composable (a voz) não busca sozinho: quem busca é o container.
    expect(AutonomiaGuideAPI.executarAcao).not.toHaveBeenCalled();
    await conferirAcao(store.messages[0]);
    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledOnce();
    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledWith(
      expect.objectContaining({ pedidoId: 'pedido-1', repeticao: true })
    );
    expect(store.messages[0].acaoEstado).toBe('feita');
  });

  it('sem o id do pedido, não repete: diz que não sabe', async () => {
    AutonomiaGuideAPI.executarAcao.mockRejectedValue(new Error('caiu'));
    const item = tocar({ pedidoId: null });
    await vi.advanceTimersByTimeAsync(60000);
    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledOnce();
    expect(item.acaoEstado).toBe('sem_certeza');
  });

  it('trocou de conta enquanto esperava: não manda pela outra', async () => {
    AutonomiaGuideAPI.executarAcao.mockRejectedValue(new Error('caiu'));
    tocar();
    await flushPromises();
    mockConta.value = 2;
    await vi.advanceTimersByTimeAsync(60000);
    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledTimes(1);
  });
});
