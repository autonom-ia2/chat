import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { useAutonomiaGuideStore } from 'dashboard/store/modules/autonomiaGuide';
import { usePonteDaVoz } from '../usePonteDaVoz';

let motor;
const mostrarPasso = vi.fn();
const esquecerGuardados = vi.fn();
const mockVoz = { semRede: false, quedas: 0 };
vi.mock('../useVozDoGuia', () => ({
  useVozDoGuia: () => ({
    estado: mockVoz,
    ligarMotor: novo => {
      motor = novo;
    },
    desligar: vi.fn(),
    mostrarPasso,
    esquecerGuardados,
  }),
}));
let mockConta;
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => {
    mockConta = mockConta || ref(1);
    return mockConta;
  },
}));
vi.mock('dashboard/composables/usePainelDoGuia', () => ({
  usePainelDoGuia: () => ({ abrir: vi.fn(), fechar: vi.fn() }),
}));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: chave => chave, locale: { value: 'pt_BR' } }),
}));

describe('usePonteDaVoz', () => {
  const store = useAutonomiaGuideStore();
  let podeEnviar;
  let enviar;
  let reenviar;
  let tentarDeNovo;
  let andamento;
  let aoResponder;
  let tela;

  const guiaDiz = (content, extra = {}) =>
    store.addAssistantMessage({ content, ...extra });
  // O que não chegou volta com a tentativa anterior, como na fila da voz.
  let guardado = {};
  const pedir = async (
    texto,
    andar,
    conversando = () => true,
    lugar = undefined
  ) => {
    const antes = guardado[texto];
    delete guardado[texto];
    try {
      return await motor.perguntar(texto, andar, conversando, lugar, antes);
    } catch (erro) {
      guardado[texto] = erro.antes;
      throw erro;
    }
  };
  const estadoDe = promessa => {
    const visto = { fim: 'esperando' };
    promessa.then(
      texto => Object.assign(visto, { fim: 'ok', texto }),
      erro => Object.assign(visto, { fim: 'erro', texto: erro.message })
    );
    return visto;
  };

  beforeEach(() => {
    guardado = {};
    store.reset();
    podeEnviar = ref(true);
    enviar = vi.fn(texto => store.addUserMessage(texto));
    tentarDeNovo = vi.fn(({ id, retomar }) => {
      if (retomar) store.tirarFalha(id);
      return retomar ? true : store.repetirPergunta(id);
    });
    reenviar = vi.fn(item => store.reenviar(item.id));
    mockVoz.semRede = false;
    andamento = ref(null);
    aoResponder = vi.fn();
    tela = mount({
      template: '<div />',
      setup() {
        usePonteDaVoz({
          enviar: (...dados) => enviar(...dados),
          reenviar: item => reenviar(item),
          tentarDeNovo: falha => tentarDeNovo(falha),
          podeEnviar: () => podeEnviar.value,
          andamento,
          aoResponder,
        });
      },
    });
  });

  afterEach(() => tela.unmount());

  it('a fala entra na conversa escrita e a resposta volta para a voz', async () => {
    const pedido = estadoDe(pedir('Cria um funil'));
    await flushPromises();
    expect(store.messages[0].message.content).toBe('Cria um funil');
    guiaDiz('Criei o funil.');
    await flushPromises();
    expect(pedido).toEqual({ fim: 'ok', texto: 'Criei o funil.' });
    expect(aoResponder).toHaveBeenCalledTimes(1);
  });

  it('encerrou a voz enquanto esperava: a resposta chega, e a tela fica onde ela está', async () => {
    const pedido = estadoDe(pedir('Cria um funil', undefined, () => false));
    await flushPromises();
    guiaDiz('Criei o funil.');
    await flushPromises();
    expect(pedido.fim).toBe('ok');
    expect(aoResponder).not.toHaveBeenCalled();
  });

  it('outra conversa ou outra conta: o que estava guardado não vai para ela', async () => {
    esquecerGuardados.mockClear();
    store.addUserMessage('Um');
    await flushPromises();
    guiaDiz('Dois');
    await flushPromises();
    expect(esquecerGuardados).not.toHaveBeenCalled();
    store.reset();
    await flushPromises();
    expect(esquecerGuardados).toHaveBeenCalledTimes(1);
    mockConta.value = 2;
    await flushPromises();
    expect(esquecerGuardados).toHaveBeenCalledTimes(2);
  });

  it('uma resposta para dois pedidos é contada uma vez, no último', async () => {
    const primeiro = estadoDe(pedir('Cria um funil'));
    await flushPromises();
    const segundo = estadoDe(pedir('Com quatro etapas'));
    await flushPromises();
    guiaDiz('Criei com quatro etapas.');
    await flushPromises();
    expect(primeiro).toEqual({ fim: 'ok', texto: null });
    expect(segundo.texto).toBe('Criei com quatro etapas.');
  });

  it('o aviso que o Guia dá sozinho não é resposta', async () => {
    const pedido = estadoDe(pedir('Cria um funil'));
    await flushPromises();
    guiaDiz('Três clientes esperam.', { aviso: { id: 1 } });
    await flushPromises();
    expect(pedido.fim).toBe('esperando');
  });

  it('falhou: a voz fica sabendo', async () => {
    const pedido = estadoDe(pedir('Cria um funil'));
    await flushPromises();
    guiaDiz('Não deu.', { repetir: 'Cria um funil' });
    await flushPromises();
    expect(pedido).toEqual({ fim: 'erro', texto: 'Não deu.' });
  });

  it('sem internet, o pedido que falhou volta com o mesmo número: o servidor não faz duas vezes', async () => {
    mockVoz.semRede = true;
    const pedido = estadoDe(pedir('Cria um funil'));
    await flushPromises();
    const { idDoEnvio } = store.messages[0];
    guiaDiz('Não deu.', { repetir: 'Cria um funil', idDoEnvio });
    await flushPromises();
    expect(pedido.fim).toBe('erro');

    const denovo = estadoDe(pedir('Cria um funil'));
    await flushPromises();
    expect(tentarDeNovo).toHaveBeenCalledTimes(1);
    expect(enviar).toHaveBeenCalledTimes(1);
    expect(store.messages.map(item => item.idDoEnvio)).toEqual([idDoEnvio]);
    guiaDiz('Criei o funil.');
    await flushPromises();
    expect(denovo).toEqual({ fim: 'ok', texto: 'Criei o funil.' });
    // Já foi: a mesma frase dita depois é outro pedido.
    pedir('Cria um funil');
    await flushPromises();
    expect(enviar).toHaveBeenCalledTimes(2);
  });

  describe('o painel mandou de novo sozinho (#4189)', () => {
    const falhou = () => ({
      repetir: 'Cria um funil',
      idDoEnvio: store.messages[0].idDoEnvio,
    });
    const cair = async extra => {
      mockVoz.semRede = true;
      const pedido = estadoDe(pedir('Cria um funil'));
      await flushPromises();
      const falha = guiaDiz('Não deu.', extra || falhou());
      await flushPromises();
      expect(pedido.fim).toBe('erro');
      mockVoz.semRede = false;
      return falha;
    };

    it('antes de a voz pedir outra vez: ela só espera, conta a resposta e abre a tela', async () => {
      const falha = await cair();
      store.repetirPergunta(falha.id);
      const denovo = estadoDe(pedir('Cria um funil'));
      await flushPromises();
      expect(enviar).toHaveBeenCalledTimes(1);
      expect(tentarDeNovo).not.toHaveBeenCalled();
      expect(store.messages).toHaveLength(1);
      guiaDiz('Criei o funil.');
      await flushPromises();
      expect(denovo).toEqual({ fim: 'ok', texto: 'Criei o funil.' });
      expect(aoResponder).toHaveBeenCalledTimes(1);
    });

    it('e já foi respondido quando a voz pede: ela conta, sem mandar', async () => {
      const falha = await cair();
      store.repetirPergunta(falha.id);
      await flushPromises();
      guiaDiz('Criei o funil.');
      await flushPromises();
      const denovo = estadoDe(pedir('Cria um funil'));
      await flushPromises();
      expect(denovo).toEqual({ fim: 'ok', texto: 'Criei o funil.' });
      expect(enviar).toHaveBeenCalledTimes(1);
      expect(tentarDeNovo).not.toHaveBeenCalled();
    });

    it('e o servidor disse que falhou: a voz fica sabendo uma vez, e não pede de novo', async () => {
      const falha = await cair();
      store.repetirPergunta(falha.id);
      await flushPromises();
      guiaDiz('O Guia não conseguiu.', { repetir: 'Cria um funil' });
      await flushPromises();
      const denovo = estadoDe(pedir('Cria um funil'));
      await flushPromises();
      expect(denovo).toEqual({ fim: 'erro', texto: 'O Guia não conseguiu.' });
      expect(guardado['Cria um funil']).toBeNull();
      expect(enviar).toHaveBeenCalledTimes(1);
      expect(tentarDeNovo).not.toHaveBeenCalled();
    });

    it('e falhou outra vez sem internet: a voz ainda pede o mesmo', async () => {
      const falha = await cair();
      mockVoz.semRede = true;
      store.repetirPergunta(falha.id);
      await flushPromises();
      const outra = guiaDiz('Não deu.', falhou());
      await flushPromises();
      mockVoz.semRede = false;
      pedir('Cria um funil');
      await flushPromises();
      expect(tentarDeNovo).toHaveBeenCalledTimes(1);
      expect(tentarDeNovo.mock.calls[0][0].id).toBe(outra.id);
      expect(enviar).toHaveBeenCalledTimes(1);
    });

    it('no instante da falha, com a internet já de volta: a voz nem fica sabendo que falhou', async () => {
      const pedido = estadoDe(pedir('Cria um funil'));
      await flushPromises();
      const falha = guiaDiz('Não deu.', falhou());
      store.repetirPergunta(falha.id);
      await flushPromises();
      expect(pedido.fim).toBe('esperando');
      guiaDiz('Criei o funil.');
      await flushPromises();
      expect(pedido).toEqual({ fim: 'ok', texto: 'Criei o funil.' });
    });

    it('a resposta é que se perdeu: a voz busca a mesma, depois do que está em curso', async () => {
      const retomar = { id: 7, pergunta: 'Cria um funil' };
      await cair({ retomar });
      const emCurso = store.abrirPendente(1, 'painel');
      const denovo = estadoDe(pedir('Cria um funil'));
      await flushPromises();
      expect(tentarDeNovo).not.toHaveBeenCalled();
      store.fecharPendente(emCurso);
      await flushPromises();
      expect(tentarDeNovo).toHaveBeenCalledTimes(1);
      expect(enviar).toHaveBeenCalledTimes(1);
      guiaDiz('Criei o funil.', { pedidoId: 7 });
      await flushPromises();
      expect(denovo).toEqual({ fim: 'ok', texto: 'Criei o funil.' });
    });

    it('com um aviso no fim da conversa: a fala que esperava a vez não se perde', async () => {
      const falha = await cair();
      guiaDiz('Três clientes esperam.', { aviso: { id: 1 } });
      podeEnviar.value = false;
      pedir('Põe quatro etapas');
      await flushPromises();
      store.repetirPergunta(falha.id);
      podeEnviar.value = true;
      await flushPromises();
      expect(enviar).toHaveBeenLastCalledWith('Põe quatro etapas', {});
    });
  });

  it('o pedido leva a tela em que ela pediu', async () => {
    mockVoz.semRede = true;
    const lugar = { tela: 'três cards' };
    estadoDe(pedir('Mova esses', undefined, undefined, lugar));
    await flushPromises();
    expect(enviar).toHaveBeenLastCalledWith('Mova esses', { lugar });
  });

  it('a mensagem do meio que não saiu: a voz fica sabendo, e o balão dela é o que vai de novo', async () => {
    mockVoz.semRede = true;
    const pedido = estadoDe(pedir('Para'));
    await flushPromises();
    store.marcarNaoEnviada(store.messages[0].id);
    await flushPromises();
    expect(pedido).toEqual({ fim: 'erro', texto: 'AUTONOMIA_GUIDE.NOT_SENT' });

    const denovo = estadoDe(pedir('Para'));
    await flushPromises();
    expect(reenviar).toHaveBeenCalledTimes(1);
    expect(store.messages).toHaveLength(1);
    guiaDiz('Parei.');
    await flushPromises();
    expect(denovo).toEqual({ fim: 'ok', texto: 'Parei.' });
  });

  it('a internet caiu e voltou antes de o "Para" cair: ele ainda vai, no mesmo balão', async () => {
    const pedido = estadoDe(pedir('Para'));
    await flushPromises();
    mockVoz.quedas += 1;
    store.marcarNaoEnviada(store.messages[0].id);
    await flushPromises();
    expect(pedido.fim).toBe('erro');
    pedir('Para');
    await flushPromises();
    expect(reenviar).toHaveBeenCalledTimes(1);
    expect(store.messages).toHaveLength(1);
  });

  it('a mesma frase dita de novo, com outros cards marcados, é outro pedido', async () => {
    mockVoz.semRede = true;
    let antes;
    motor
      .perguntar('Mova esses', undefined, () => true, { tela: 'três cards' })
      .catch(erro => {
        antes = erro.antes;
      });
    await flushPromises();
    const { idDoEnvio } = store.messages[0];
    guiaDiz('Não deu.', { repetir: 'Mova esses', idDoEnvio });
    await flushPromises();
    mockVoz.semRede = false;

    const outros = { tela: 'outros cards' };
    motor.perguntar('Mova esses', undefined, () => true, outros);
    await flushPromises();
    expect(tentarDeNovo).not.toHaveBeenCalled();
    expect(enviar).toHaveBeenLastCalledWith('Mova esses', { lugar: outros });
    motor.perguntar('Mova esses', undefined, () => true, {}, antes);
    await flushPromises();
    expect(tentarDeNovo).toHaveBeenCalledTimes(1);
    expect(enviar).toHaveBeenCalledTimes(2);
  });

  it('pediu escrevendo e corrigiu falando: a voz conta a resposta que chegou antes da confirmação', async () => {
    store.addUserMessage('Cria um funil');
    store.registrarPedidoPendente(store.abrirPendente(1, 'painel'), 10);
    const correcao = estadoDe(pedir('Com quatro etapas'));
    await flushPromises();
    guiaDiz('Criei com quatro etapas.', { pedidoId: 10 });
    await flushPromises();
    expect(correcao.fim).toBe('esperando');
    store.marcarJunto(store.messages[1].id, 11, 10);
    await flushPromises();
    expect(correcao.texto).toBe('Criei com quatro etapas.');
    expect(aoResponder).toHaveBeenCalledTimes(1);
  });

  describe('reabriu a mesma conversa pelo histórico', () => {
    const reabrir = id => store.hidratar({ id, turnos: [] }, {});
    beforeEach(async () => {
      store.addUserMessage('Um');
      store.definirConversa(9);
      await flushPromises();
      esquecerGuardados.mockClear();
    });

    it('o que estava guardado continua dela; em outra, não', async () => {
      reabrir(9);
      await flushPromises();
      expect(esquecerGuardados).not.toHaveBeenCalled();
      store.addUserMessage('Dois');
      await flushPromises();
      reabrir(8);
      await flushPromises();
      expect(esquecerGuardados).toHaveBeenCalledTimes(1);
    });

    it('a pergunta em curso continua dela: a voz conta a resposta, uma vez só', async () => {
      const espera = estadoDe(pedir('Quantos vão receber?'));
      await flushPromises();
      const turno = {
        pedido_id: store.messages[1].idDoEnvio,
        pergunta: 'Quantos vão receber?',
        status: 'pending',
      };
      store.hidratar({ id: 9, turnos: [turno] }, {});
      await flushPromises();
      guiaDiz('Vão 300 pessoas.', { pedidoId: turno.pedido_id });
      await flushPromises();
      expect(espera.texto).toBe('Vão 300 pessoas.');
      expect(aoResponder).toHaveBeenCalledTimes(1);
    });

    it('a que o painel devolveu à conversa reaberta também continua dela', async () => {
      const espera = estadoDe(pedir('Só de hoje'));
      await flushPromises();
      const { idDoEnvio } = store.messages[1];
      store.hidratar({ id: 9, turnos: [] }, {});
      await flushPromises();
      // O histórico chegou antes de o envio terminar, com a resposta de outra pergunta.
      guiaDiz('Pronto.', { pedidoId: 'outro' });
      await flushPromises();
      expect(espera.fim).toBe('esperando');
      store.devolverPergunta('Só de hoje', { idDoEnvio });
      await flushPromises();
      guiaDiz('Hoje foram 12.', { pedidoId: idDoEnvio });
      await flushPromises();
      expect(espera.texto).toBe('Hoje foram 12.');
      expect(aoResponder).toHaveBeenCalledTimes(1);
    });

    it.each([
      ['o balão não volta', () => vi.advanceTimersByTime(30000)],
      ['ela abre outra conversa', () => reabrir(8)],
    ])('a fala some e %s: a fila não fica presa', async (_, acontece) => {
      const espera = estadoDe(pedir('Só de hoje'));
      await flushPromises();
      vi.useFakeTimers();
      store.hidratar({ id: 9, turnos: [] }, {});
      await flushPromises();
      expect(espera.fim).toBe('esperando');
      acontece();
      await flushPromises();
      vi.useRealTimers();
      expect(espera).toEqual({ fim: 'ok', texto: null });
    });

    it('a resposta que já veio com a conversa reaberta também é contada', async () => {
      const espera = estadoDe(pedir('Quantos vão receber?'));
      await flushPromises();
      const turno = {
        pedido_id: store.messages[1].idDoEnvio,
        pergunta: 'Quantos vão receber?',
        status: 'done',
        resposta: 'Vão 300 pessoas.',
      };
      store.hidratar({ id: 9, turnos: [turno] }, {});
      await flushPromises();
      expect(espera.texto).toBe('Vão 300 pessoas.');
    });

    it('o que esperava a vez vai', async () => {
      podeEnviar.value = false;
      pedir('Cria um funil');
      await flushPromises();
      reabrir(9);
      podeEnviar.value = true;
      await flushPromises();
      expect(enviar).toHaveBeenCalledWith('Cria um funil', {});
    });

    it('o que já tinha chegado não vai outra vez, e a voz conta a resposta', async () => {
      mockVoz.semRede = true;
      estadoDe(pedir('Com quatro etapas'));
      await flushPromises();
      const { idDoEnvio } = store.messages[1];
      store.marcarNaoEnviada(store.messages[1].id);
      await flushPromises();
      mockVoz.semRede = false;
      const turno = { pedido_id: 'um', pergunta: 'Um' };
      const correcao = {
        pedido_id: idDoEnvio,
        junto_de: 'um',
        pergunta: 'Com quatro etapas',
      };
      Object.assign(turno, { status: 'done', resposta: 'Fiz os dois.' });
      store.hidratar({ id: 9, turnos: [turno, correcao] }, {});
      await flushPromises();
      const denovo = estadoDe(pedir('Com quatro etapas'));
      await flushPromises();
      expect(denovo.texto).toBe('Fiz os dois.');
      expect(enviar).toHaveBeenCalledTimes(1);
      expect(reenviar).not.toHaveBeenCalled();
    });

    it('o que não tinha chegado vai com o mesmo número', async () => {
      mockVoz.semRede = true;
      estadoDe(pedir('Cria um funil'));
      await flushPromises();
      const { idDoEnvio } = store.messages[1];
      guiaDiz('Não deu.', { repetir: 'Cria um funil', idDoEnvio });
      await flushPromises();
      mockVoz.semRede = false;
      reabrir(9);
      await flushPromises();
      pedir('Cria um funil');
      await flushPromises();
      expect(enviar).toHaveBeenLastCalledWith('Cria um funil', {
        repetida: { idDoEnvio },
      });
    });
  });

  it('ela mesma mandou de novo pelo balão: a voz não manda outra vez, e conta a resposta', async () => {
    mockVoz.semRede = true;
    estadoDe(pedir('Cria um funil'));
    estadoDe(pedir('Para'));
    await flushPromises();
    store.messages.forEach(({ id }) => store.marcarNaoEnviada(id));
    await flushPromises();
    store.reenviar(store.messages[1].id);
    await flushPromises();
    guiaDiz('Parei.');
    await flushPromises();

    const denovo = estadoDe(pedir('Para'));
    await flushPromises();
    expect(denovo).toEqual({ fim: 'ok', texto: 'Parei.' });
    expect(reenviar).not.toHaveBeenCalled();
    expect(enviar).toHaveBeenCalledTimes(2);

    // A outra continua não enviada: essa a voz manda.
    pedir('Cria um funil');
    await flushPromises();
    expect(reenviar).toHaveBeenCalledTimes(1);
  });

  it('mandou de novo pelo balão e falhou outra vez: a voz tenta uma vez só', async () => {
    mockVoz.semRede = true;
    estadoDe(pedir('Para'));
    await flushPromises();
    const { id } = store.messages[0];
    store.marcarNaoEnviada(id);
    await flushPromises();
    mockVoz.semRede = false;
    store.reenviar(id);
    await flushPromises();
    store.marcarNaoEnviada(id);
    await flushPromises();
    pedir('Para');
    await flushPromises();
    expect(reenviar).toHaveBeenCalledTimes(1);
    expect(store.messages).toHaveLength(1);
  });

  it('mandou de novo pelo balão, e não se sabe se chegou: a voz repete com o mesmo número', async () => {
    mockVoz.semRede = true;
    estadoDe(pedir('Cria um funil'));
    await flushPromises();
    const { id, idDoEnvio } = store.messages[0];
    store.marcarNaoEnviada(id);
    await flushPromises();
    mockVoz.semRede = false;
    store.reenviar(id);
    await flushPromises();
    guiaDiz('Não deu.', { repetir: 'Cria um funil', idDoEnvio });
    await flushPromises();
    pedir('Cria um funil');
    await flushPromises();
    expect(tentarDeNovo).toHaveBeenCalledTimes(1);
    expect(enviar).toHaveBeenCalledTimes(1);
    expect(store.messages.map(item => item.idDoEnvio)).toEqual([idDoEnvio]);
  });

  it('espera a vez quando o painel ainda não pode enviar', async () => {
    podeEnviar.value = false;
    pedir('Cria um funil');
    await flushPromises();
    expect(store.messages).toHaveLength(0);
    podeEnviar.value = true;
    await flushPromises();
    expect(store.messages).toHaveLength(1);
  });

  it('entrega à voz a etapa e o texto que vai surgindo', async () => {
    const andar = vi.fn();
    pedir('Cria um funil', andar);
    await flushPromises();
    andamento.value = { etapa: 'executar_acao', texto: '' };
    await flushPromises();
    andamento.value = { etapa: 'executar_acao', texto: 'Criei o funil.' };
    await flushPromises();
    expect(andar).toHaveBeenLastCalledWith(
      expect.objectContaining({ texto: 'Criei o funil.' })
    );
  });

  it('a conversa da tela mudou: ninguém fica esperando', async () => {
    const pedido = estadoDe(pedir('Cria um funil'));
    await flushPromises();
    store.reset();
    await flushPromises();
    expect(pedido).toEqual({ fim: 'ok', texto: null });
  });

  it('trocou de conversa enquanto esperava a vez: o pedido não vai para a outra', async () => {
    store.addUserMessage('Antiga');
    podeEnviar.value = false;
    const pedido = estadoDe(pedir('Cria um funil'));
    await flushPromises();
    store.reset();
    podeEnviar.value = true;
    await flushPromises();
    expect(pedido).toEqual({ fim: 'ok', texto: null });
    expect(store.messages).toHaveLength(0);
  });

  it('trocou de conta enquanto esperava a vez, com a conversa vazia: o pedido não vai para a outra', async () => {
    podeEnviar.value = false;
    const pedido = estadoDe(pedir('Cria um funil'));
    await flushPromises();
    mockConta.value += 1;
    podeEnviar.value = true;
    await flushPromises();
    expect(pedido).toEqual({ fim: 'ok', texto: null });
    expect(store.messages).toHaveLength(0);
  });

  it('falou enquanto a conversa guardada abria: o pedido entra nela', async () => {
    podeEnviar.value = false;
    pedir('Cria um funil');
    await flushPromises();
    store.addUserMessage('De ontem');
    await flushPromises();
    podeEnviar.value = true;
    await flushPromises();
    expect(store.messages.map(({ message }) => message.content)).toEqual([
      'De ontem',
      'Cria um funil',
    ]);
  });

  it('dois pedidos esperando a vez: o segundo só sai quando o painel aceita outro', async () => {
    podeEnviar.value = false;
    enviar.mockImplementation(texto => {
      podeEnviar.value = false;
      return store.addUserMessage(texto);
    });
    pedir('Cria um funil');
    pedir('Com quatro etapas');
    await flushPromises();
    podeEnviar.value = true;
    await flushPromises();
    expect(store.messages).toHaveLength(1);
    podeEnviar.value = true;
    await flushPromises();
    expect(store.messages).toHaveLength(2);
  });

  describe('corrigiu enquanto o Guia trabalhava, e a resposta chegou antes da confirmação', () => {
    let primeiro;
    let correcao;
    let mensagem;
    let andarDoPrimeiro;
    let andarDaCorrecao;

    beforeEach(async () => {
      andarDoPrimeiro = vi.fn();
      andarDaCorrecao = vi.fn();
      primeiro = estadoDe(pedir('Cria um funil', andarDoPrimeiro));
      await flushPromises();
      store.registrarPedidoPendente(store.abrirPendente(1, 'painel'), 10);
      correcao = estadoDe(pedir('Com quatro etapas', andarDaCorrecao));
      await flushPromises();
      mensagem = store.messages[1].id;
    });

    it('o texto que surge é do pedido em curso até a correção entrar nele', async () => {
      andamento.value = { etapa: 'escrever', texto: 'Criei o funil.' };
      await flushPromises();
      expect(andarDoPrimeiro).toHaveBeenCalledTimes(1);
      expect(andarDaCorrecao).not.toHaveBeenCalled();

      store.marcarJunto(mensagem, 11, 10);
      andamento.value = { etapa: 'escrever', texto: 'Com quatro etapas.' };
      await flushPromises();
      expect(andarDaCorrecao).toHaveBeenCalledTimes(1);
    });

    it('virou a pergunta seguinte: a voz conta a resposta dela, e não a anterior', async () => {
      guiaDiz('Criei o funil.', { pedidoId: 10, antesDosPedidos: [11] });
      await flushPromises();
      expect(primeiro.texto).toBe('Criei o funil.');
      expect(correcao.fim).toBe('esperando');

      store.marcarJunto(mensagem, 11, 10);
      await flushPromises();
      expect(correcao.fim).toBe('esperando');
      guiaDiz('Pus quatro etapas.', { pedidoId: 11 });
      await flushPromises();
      expect(correcao.texto).toBe('Pus quatro etapas.');
    });

    it('virou pergunta comum: idem', async () => {
      guiaDiz('Criei o funil.', { pedidoId: 10 });
      await flushPromises();
      guiaDiz('Pus quatro etapas.', { pedidoId: 12 });
      await flushPromises();
      expect(correcao.texto).toBe('Pus quatro etapas.');
    });

    it('a resposta do primeiro se perdeu e voltou: a voz conta as duas, cada uma na sua vez', async () => {
      const falha = guiaDiz('Não deu.', {
        retomar: { id: 10, pergunta: 'Cria um funil' },
      });
      store.tirarFalha(falha.id);
      await flushPromises();
      expect([primeiro.fim, correcao.fim]).toEqual(['esperando', 'esperando']);
      guiaDiz('Criei o funil.', { pedidoId: 10 });
      await flushPromises();
      expect(primeiro.texto).toBe('Criei o funil.');
      expect(correcao.fim).toBe('esperando');
      guiaDiz('Pus quatro etapas.', { pedidoId: 12 });
      await flushPromises();
      expect(correcao.texto).toBe('Pus quatro etapas.');
    });

    it('a resposta do primeiro se perdeu e ficou o aviso: a falha é dele, e não da correção', async () => {
      guiaDiz('Não deu.', { retomar: { id: 10, pergunta: 'Cria um funil' } });
      store.fecharPendente(store.pendente().chave);
      await flushPromises();
      expect(primeiro.fim).toBe('erro');
      expect(correcao.fim).toBe('esperando');
    });

    it('entrou no trabalho, e a resposta dele se perdeu e voltou: a voz conta', async () => {
      store.marcarJunto(mensagem, 11, 10);
      await flushPromises();
      mockVoz.quedas += 1;
      store.fecharPendente(store.pendente().chave);
      const falha = guiaDiz('Não deu.', {
        retomar: { id: 10, pergunta: 'Cria um funil' },
      });
      await flushPromises();
      expect(correcao.fim).toBe('erro');
      store.tirarFalha(falha.id);
      await flushPromises();
      const denovo = estadoDe(pedir('Com quatro etapas'));
      await flushPromises();
      expect(denovo.fim).toBe('esperando');
      guiaDiz('Criei com quatro etapas.', { pedidoId: 10 });
      await flushPromises();
      expect(denovo.texto).toBe('Criei com quatro etapas.');
    });

    it('a correção tinha chegado, e só a confirmação se perdeu: a fila não fica presa nela', async () => {
      mockVoz.quedas += 1;
      store.marcarNaoEnviada(mensagem);
      await flushPromises();
      expect(correcao.fim).toBe('erro');
      guiaDiz('Criei com quatro etapas.', { pedidoId: 10 });
      store.fecharPendente(store.pendente().chave);
      await flushPromises();
      expect(primeiro.fim).toBe('ok');

      reenviar.mockImplementation(({ id }) => {
        store.reenviar(id);
        store.marcarEsperando(id, true);
      });
      const denovo = estadoDe(pedir('Com quatro etapas'));
      await flushPromises();
      expect(denovo.fim).toBe('esperando');
      // O servidor diz que ela já tinha entrado, e o painel a põe acima da resposta.
      store.marcarEsperando(mensagem, false);
      store.subirParaAntesDaResposta(mensagem, 10);
      store.marcarJunto(mensagem, 11, 10);
      await flushPromises();
      expect(denovo).toEqual({ fim: 'ok', texto: null });
    });

    it('foi de novo e virou a pergunta seguinte: a resposta do trabalho anterior não é a dela', async () => {
      mockVoz.quedas += 1;
      store.marcarNaoEnviada(mensagem);
      await flushPromises();
      reenviar.mockImplementation(({ id }) => {
        store.reenviar(id);
        store.marcarEsperando(id, true);
      });
      const denovo = estadoDe(pedir('Com quatro etapas'));
      await flushPromises();
      store.marcarEsperando(mensagem, false);
      guiaDiz('Criei o funil.', { pedidoId: 10 });
      await flushPromises();
      expect(primeiro.texto).toBe('Criei o funil.');
      expect(denovo.fim).toBe('esperando');
      guiaDiz('Pus quatro etapas.', { pedidoId: 12 });
      await flushPromises();
      expect(denovo.texto).toBe('Pus quatro etapas.');
    });

    describe('foi de novo, e o Guia já trabalhava nela', () => {
      let denovo;
      let idDoEnvio;
      beforeEach(async () => {
        mockVoz.quedas += 1;
        store.marcarNaoEnviada(mensagem);
        await flushPromises();
        guiaDiz('Criei o funil.', { pedidoId: 10 });
        store.fecharPendente(store.pendente().chave);
        ({ idDoEnvio } = store.messages.find(({ id }) => id === mensagem));
        store.registrarPedidoPendente(store.abrirPendente(1, 'x'), idDoEnvio);
        await flushPromises();
        denovo = estadoDe(pedir('Com quatro etapas'));
        await flushPromises();
        expect(denovo.fim).toBe('esperando');
        store.fecharPendente(store.pendente().chave);
      });

      it('a voz conta a resposta', async () => {
        guiaDiz('Pus quatro etapas.', { pedidoId: idDoEnvio });
        await flushPromises();
        expect(denovo.texto).toBe('Pus quatro etapas.');
      });

      it('a resposta se perdeu: a fila não fica presa', async () => {
        guiaDiz('Não deu.', { retomar: { id: idDoEnvio, pergunta: 'x' } });
        await flushPromises();
        expect(denovo.fim).toBe('erro');
      });
    });

    it('foi de novo, e a resposta dela já estava na tela: a voz conta, e a fila segue', async () => {
      mockVoz.quedas += 1;
      store.marcarNaoEnviada(mensagem);
      await flushPromises();
      guiaDiz('Criei o funil.', { pedidoId: 10 });
      const { idDoEnvio } = store.messages.find(({ id }) => id === mensagem);
      guiaDiz('Pus quatro etapas.', { pedidoId: idDoEnvio });
      await flushPromises();
      const denovo = estadoDe(pedir('Com quatro etapas'));
      await flushPromises();
      store.subirParaAntesDaResposta(mensagem, idDoEnvio);
      await flushPromises();
      expect(denovo.texto).toBe('Pus quatro etapas.');
    });

    it('entrou num terceiro trabalho: a resposta do primeiro não é a dela', async () => {
      store.marcarJunto(mensagem, 11, 20);
      guiaDiz('Criei o funil.', { pedidoId: 10 });
      await flushPromises();
      expect(primeiro.texto).toBe('Criei o funil.');
      expect(correcao.fim).toBe('esperando');
      guiaDiz('Pus quatro etapas.', { pedidoId: 20 });
      await flushPromises();
      expect(correcao.texto).toBe('Pus quatro etapas.');
    });

    it('entrou no mesmo trabalho: não conta de novo', async () => {
      guiaDiz('Criei com quatro etapas.', { pedidoId: 10 });
      await flushPromises();
      store.marcarJunto(mensagem, 11, 10);
      await flushPromises();
      expect(correcao).toEqual({ fim: 'ok', texto: null });
    });
  });
});
