import { defineComponent, nextTick } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import {
  abrirMicrofone,
  conectar,
  fecharAudio,
} from 'dashboard/composables/audioDaLigacaoWaha';
import { useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';
import { ESTADOS } from '../estados';
import { rascunhoDaSaida, useLigarParaOCliente } from '../useLigarParaOCliente';

vi.mock('dashboard/api/ligacoesWaha', () => ({
  default: { ligar: vi.fn(), desligar: vi.fn(), desistir: vi.fn() },
}));

vi.mock('dashboard/composables/audioDaLigacaoWaha', () => ({
  ERRO_DO_MICROFONE: {
    BLOQUEADO: 'bloqueado',
    SEM_MICROFONE: 'sem_microfone',
    OCUPADO: 'ocupado',
  },
  motivoDoErroDoMicrofone: erro =>
    erro?.name === 'NotAllowedError' ? 'bloqueado' : 'ocupado',
  abrirMicrofone: vi.fn(),
  conectar: vi.fn(),
  fecharAudio: vi.fn(),
}));

const PEDIDO = {
  ref: 'r-1',
  conversationDisplayId: 42,
  inboxId: 7,
  caixa: 'Vendas',
  contato: { nome: 'Carlos Pereira' },
};
const RESPOSTA = {
  data: {
    call: { id: 90, call_id: 'M90', conversation_id: 500 },
    audio_url: 'wss://motor/c2y/calls/audio?token=x',
  },
};

describe('o atendente liga para o cliente (#3509)', () => {
  let ligacoes;
  let fluxo;
  let aoFecharOAudio;
  let aoEntrarNaLigacao;
  let opcoesDoAudio;
  let wrapper;

  const montar = () => {
    wrapper = mount(
      defineComponent({
        setup() {
          fluxo = useLigarParaOCliente({
            ligacoes,
            aoFecharOAudio,
            aoEntrarNaLigacao,
            temModelo: inboxId => inboxId === PEDIDO.inboxId,
          });
          return () => null;
        },
      })
    );
  };
  const ligar = async (pedido = PEDIDO) => {
    ligacoes.pedirLigacao(pedido);
    await flushPromises();
  };
  const cartao = () => ligacoes.ligacoes[0];

  beforeEach(() => {
    vi.clearAllMocks();
    setActivePinia(createPinia());
    ligacoes = useLigacoesWahaStore();
    aoFecharOAudio = vi.fn();
    aoEntrarNaLigacao = vi.fn();
    opcoesDoAudio = null;
    abrirMicrofone.mockResolvedValue({});
    LigacoesWahaAPI.ligar.mockResolvedValue(RESPOSTA);
    LigacoesWahaAPI.desligar.mockResolvedValue({});
    LigacoesWahaAPI.desistir.mockResolvedValue({});
    conectar.mockImplementation(async (_url, opcoes) => {
      opcoesDoAudio = opcoes;
    });
    window.AudioContext = vi.fn(() => ({
      createOscillator: () => ({
        frequency: {},
        connect: vi.fn(node => node),
        start: vi.fn(),
        stop: vi.fn(),
      }),
      createGain: () => ({ gain: {}, connect: vi.fn() }),
      currentTime: 0,
      destination: {},
    }));
    montar();
  });

  afterEach(() => wrapper.unmount());

  it('abre o microfone antes de chamar; depois liga, registra e conecta o áudio já chamando', async () => {
    await ligar();

    expect(abrirMicrofone.mock.invocationCallOrder[0]).toBeLessThan(
      LigacoesWahaAPI.ligar.mock.invocationCallOrder[0]
    );
    expect(LigacoesWahaAPI.ligar).toHaveBeenCalledWith(42, 'r-1');
    expect(conectar).toHaveBeenCalledWith(
      'wss://motor/c2y/calls/audio?token=x',
      expect.any(Object)
    );
    expect(cartao()).toMatchObject({ id: 90, estado: ESTADOS.CHAMANDO });
  });

  it('microfone liberado: enquanto o servidor prepara a ligação, o cartão não pede mais o microfone (#3564)', async () => {
    let responder;
    LigacoesWahaAPI.ligar.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );

    await ligar();

    expect(cartao()).toMatchObject({
      estado: ESTADOS.ABRINDO_MICROFONE,
      saida: expect.objectContaining({ microfonePronto: true }),
    });
    responder(RESPOSTA);
    await flushPromises();
    expect(cartao()).toMatchObject({ id: 90, estado: ESTADOS.CHAMANDO });
  });

  it('o servidor achou o número, mas a consulta demorou (tentar_ja): pede de novo sozinho, uma vez, sem mostrar falha (#3564)', async () => {
    const demorou = { response: { data: { error: 'tentar_ja' } } };
    LigacoesWahaAPI.ligar
      .mockRejectedValueOnce(demorou)
      .mockResolvedValueOnce(RESPOSTA);

    await ligar();

    expect(LigacoesWahaAPI.ligar).toHaveBeenCalledTimes(2);
    expect(LigacoesWahaAPI.ligar).toHaveBeenLastCalledWith(42, 'r-1');
    expect(cartao()).toMatchObject({ id: 90, estado: ESTADOS.CHAMANDO });
  });

  it('tentar_ja de novo na segunda vez: não insiste, e o cartão diz que não deu', async () => {
    LigacoesWahaAPI.ligar.mockRejectedValue({
      response: { data: { error: 'tentar_ja' } },
    });

    await ligar();

    expect(LigacoesWahaAPI.ligar).toHaveBeenCalledTimes(2);
    expect(cartao().estado).toBe(ESTADOS.NAO_LIGOU);
  });

  it('cancelou durante a consulta e o servidor respondeu tentar_ja: não pede de novo nem abre o áudio', async () => {
    let recusar;
    LigacoesWahaAPI.ligar.mockReturnValue(
      new Promise((_, reject) => {
        recusar = reject;
      })
    );
    await ligar();
    expect(cartao().saida.microfonePronto).toBe(true);

    fluxo.cancelar(cartao());
    recusar({ response: { data: { error: 'tentar_ja' } } });
    await flushPromises();

    expect(LigacoesWahaAPI.desistir).toHaveBeenCalledWith('r-1');
    expect(LigacoesWahaAPI.ligar).toHaveBeenCalledTimes(1);
    expect(ligacoes.ligacoes).toHaveLength(0);
    expect(conectar).not.toHaveBeenCalled();
  });

  it('microfone negado: o cliente nunca é chamado', async () => {
    abrirMicrofone.mockRejectedValue({ name: 'NotAllowedError' });

    await ligar();

    expect(LigacoesWahaAPI.ligar).not.toHaveBeenCalled();
    expect(cartao().estado).toBe(ESTADOS.MICROFONE_BLOQUEADO);
    expect(fecharAudio).toHaveBeenCalled();
  });

  it('o status do motor no socket: tocando no cliente, atendeu e terminou', async () => {
    await ligar();

    opcoesDoAudio.aoStatus({ status: 'ringing', reason: 'calling' });
    expect(cartao().estado).toBe(ESTADOS.CHAMANDO);
    opcoesDoAudio.aoStatus({ status: 'ringing', reason: 'peer_ringing' });
    expect(cartao().estado).toBe(ESTADOS.TOCANDO_NO_CLIENTE);
    opcoesDoAudio.aoStatus({ status: 'in_progress' });
    expect(cartao().estado).toBe(ESTADOS.EM_LIGACAO);
    await nextTick();
    expect(aoEntrarNaLigacao).toHaveBeenCalledWith(
      expect.objectContaining({ id: 90 })
    );
    opcoesDoAudio.aoStatus({
      status: 'completed',
      reason: 'hangup_remote',
      durationSeconds: 30,
    });
    expect(cartao()).toMatchObject({
      estado: ESTADOS.ENCERRADA,
      duracaoFinal: 30,
    });
  });

  it('ocupado: o cartão diz e oferece a mensagem pronta de ocupado', async () => {
    await ligar();

    opcoesDoAudio.aoStatus({ status: 'no_answer', reason: 'busy' });

    expect(cartao().estado).toBe(ESTADOS.OCUPADO);
    expect(rascunhoDaSaida(cartao().estado)).toBe('RASCUNHO_OCUPADO');
  });

  it.each([
    ['sem_whatsapp', ESTADOS.SEM_WHATSAPP],
    ['limite', ESTADOS.LIMITE],
    ['nao_ligou', ESTADOS.NAO_LIGOU],
    ['em_ligacao', ESTADOS.JA_EM_LIGACAO],
  ])('o servidor não ligou (%s): %s, sem áudio', async (erro, estado) => {
    LigacoesWahaAPI.ligar.mockRejectedValue({
      response: { status: 422, data: { error: erro } },
    });

    await ligar();

    expect(cartao().estado).toBe(estado);
    expect(conectar).not.toHaveBeenCalled();
    expect(fecharAudio).toHaveBeenCalled();
  });

  it('caixa desconectada: leva quem reconecta, ou diz a quem pedir', async () => {
    LigacoesWahaAPI.ligar.mockRejectedValue({
      response: {
        status: 422,
        data: {
          error: 'caixa_desconectada',
          reconnect_via: null,
          ask_names: ['Ana', 'Bia'],
        },
      },
    });

    await ligar();

    expect(cartao()).toMatchObject({
      estado: ESTADOS.CAIXA_DESCONECTADA,
      saida: { podeReconectar: false, quemReconecta: ['Ana', 'Bia'] },
    });
  });

  it('Híbrido desconectado (#3748): o cartão sabe se a mensagem sai e se a caixa tem modelo', async () => {
    LigacoesWahaAPI.ligar.mockRejectedValue({
      response: {
        status: 422,
        data: {
          error: 'caixa_desconectada',
          reconnect_via: 'hibrido',
          ask_names: [],
          hybrid: true,
          messages_still_go: false,
        },
      },
    });

    await ligar();

    expect(cartao()).toMatchObject({
      estado: ESTADOS.CAIXA_DESCONECTADA,
      saida: {
        podeReconectar: true,
        caminho: 'hibrido',
        hibrido: true,
        mensagemSai: false,
        temModelo: true,
      },
    });
  });

  it('já em ligação em outra aba: o cartão leva a ligação de lá para "Abrir a ligação"', async () => {
    const outra = {
      id: 77,
      status: 'in-progress',
      caller: { name: 'Ana Souza' },
    };
    LigacoesWahaAPI.ligar.mockRejectedValue({
      response: { status: 422, data: { error: 'em_ligacao', outra } },
    });

    await ligar();

    expect(cartao()).toMatchObject({
      estado: ESTADOS.JA_EM_LIGACAO,
      saida: { outra },
    });
  });

  it('cancelou enquanto o navegador perguntava do microfone: depois de Permitir, o cliente não é chamado', async () => {
    let permitir;
    abrirMicrofone.mockReturnValue(
      new Promise(resolve => {
        permitir = resolve;
      })
    );
    await ligar();

    fluxo.cancelar(cartao());
    permitir({});
    await flushPromises();

    expect(LigacoesWahaAPI.ligar).not.toHaveBeenCalled();
    expect(ligacoes.ligacoes).toHaveLength(0);
    expect(fecharAudio).toHaveBeenCalled();
  });

  it('o cliente não atendeu em 2 minutos: o cartão diz e o servidor desliga como "não atendeu"', async () => {
    vi.useFakeTimers();
    try {
      await ligar();

      vi.advanceTimersByTime(2 * 60 * 1000);

      expect(cartao().estado).toBe(ESTADOS.NAO_ATENDEU);
      expect(LigacoesWahaAPI.desligar).toHaveBeenCalledWith(90, {
        semResposta: true,
      });
    } finally {
      vi.useRealTimers();
    }
  });

  it('a ligação que o servidor achou já encerrada: o cartão de fim, sem áudio', async () => {
    LigacoesWahaAPI.ligar.mockResolvedValue({
      data: {
        call: {
          ...RESPOSTA.data.call,
          estado: 'no_answer',
          end_reason: 'busy',
        },
        audio_url: null,
      },
    });

    await ligar();

    expect(cartao().estado).toBe(ESTADOS.OCUPADO);
    expect(conectar).not.toHaveBeenCalled();
  });

  it('a ligação que o servidor achou já atendida: o cartão já está em ligação', async () => {
    LigacoesWahaAPI.ligar.mockResolvedValue({
      data: {
        call: { ...RESPOSTA.data.call, estado: 'in_progress' },
        audio_url: RESPOSTA.data.audio_url,
      },
    });

    await ligar();

    expect(cartao().estado).toBe(ESTADOS.EM_LIGACAO);
    expect(conectar).toHaveBeenCalled();
  });

  it('cancelou enquanto o servidor chamava: desliga a ligação que acabou de sair', async () => {
    let responder;
    LigacoesWahaAPI.ligar.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    await ligar();

    fluxo.cancelar(cartao());
    responder(RESPOSTA);
    await flushPromises();

    expect(ligacoes.ligacoes).toHaveLength(0);
    expect(LigacoesWahaAPI.desligar).toHaveBeenCalledWith(90);
    expect(conectar).not.toHaveBeenCalled();
  });

  it('cancelar chamando: desliga pelo registro', async () => {
    await ligar();

    fluxo.cancelar(cartao());

    expect(LigacoesWahaAPI.desligar).toHaveBeenCalledWith(90);
    expect(ligacoes.ligacoes).toHaveLength(0);
  });

  it('o áudio não conectou: cancela e diz que não deu para ligar', async () => {
    conectar.mockRejectedValue(4404);

    await ligar();

    expect(LigacoesWahaAPI.desligar).toHaveBeenCalledWith(90);
    expect(cartao().estado).toBe(ESTADOS.NAO_LIGOU);
  });

  it('tentar de novo: um cartão novo, com outro ref, para a mesma conversa', async () => {
    await ligar();
    opcoesDoAudio.aoStatus({ status: 'no_answer', reason: 'ringing_timeout' });

    fluxo.ligarDeNovo(cartao());
    await flushPromises();

    expect(ligacoes.ligacoes).toHaveLength(1);
    expect(LigacoesWahaAPI.ligar).toHaveBeenCalledTimes(2);
    const [conversa, ref] = LigacoesWahaAPI.ligar.mock.calls[1];
    expect(conversa).toBe(42);
    expect(ref).not.toBe('r-1');
  });

  it.each([
    [ESTADOS.OCUPADO, 'RASCUNHO_OCUPADO'],
    [ESTADOS.NAO_ATENDEU, 'RASCUNHO_SEM_RESPOSTA'],
    [ESTADOS.RECUSADA, 'RASCUNHO_SEM_RESPOSTA'],
    [ESTADOS.NAO_CHEGOU, 'RASCUNHO_SEM_RESPOSTA'],
    [ESTADOS.CAIU, 'RASCUNHO_CAIU'],
    [ESTADOS.SEM_SOM, 'RASCUNHO_CAIU'],
    [ESTADOS.LIMITE, 'RASCUNHO_QUERO_LIGAR'],
    [ESTADOS.NAO_LIGOU, 'RASCUNHO_QUERO_LIGAR'],
    [ESTADOS.MICROFONE_BLOQUEADO, 'RASCUNHO_QUERO_LIGAR'],
  ])(
    'a mensagem pronta de %s é %s (nunca diz que ligou se não ligou)',
    (estado, chave) => {
      expect(rascunhoDaSaida(estado)).toBe(chave);
    }
  );
});
