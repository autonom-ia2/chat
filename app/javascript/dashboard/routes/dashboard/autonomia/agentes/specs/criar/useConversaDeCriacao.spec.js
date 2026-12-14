import { defineComponent, nextTick, reactive } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import {
  useConversaDeCriacao,
  ESPERA_DEMORANDO_MS,
  PRAZO_DA_RESPOSTA_MS,
  PRAZO_DAS_SUBIDAS_MS,
} from '../../composables/useConversaDeCriacao';
import { MAX_FONTES } from '../../utils/pagina';

const store = vi.hoisted(() => ({
  dispatch: vi.fn(),
  commit: vi.fn(),
  state: null,
}));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return {
    useStore: () => store,
    useMapGetter: nome => computed(() => store.state[nome]),
  };
});
const fotos = vi.hoisted(() => ({ upload: vi.fn() }));
vi.mock('dashboard/api/autonomia/builderImages', () => ({ default: fotos }));
const conversaApi = vi.hoisted(() => ({ sendMessage: vi.fn() }));
vi.mock('dashboard/api/autonomia/buildThreads', () => ({
  default: conversaApi,
}));

const prepararStore = (extra = {}) => {
  store.state = reactive({
    'autonomiaBuildThreads/getMessages': [],
    'autonomiaBuildThreads/getStatus': null,
    'autonomiaBuildThreads/getPhase': 'interviewing',
    'autonomiaBuildThreads/getError': null,
    'autonomiaBuildThreads/getThread': null,
    'autonomiaBuildThreads/getThreadState': {},
    'autonomiaBuildThreads/getAgent': null,
    'autonomiaBuildThreads/getUIFlags': { creating: false, sending: false },
    'autonomiaSources/getSources': [],
    ...extra,
  });
  store.dispatch.mockReset();
  store.dispatch.mockResolvedValue(null);
  store.commit.mockReset();
  conversaApi.sendMessage.mockReset().mockResolvedValue({ data: {} });
  fotos.upload.mockReset();
};

const montar = (opcoes = { modelo: 'support' }) => {
  let conversa;
  const Casca = defineComponent({
    setup() {
      conversa = useConversaDeCriacao(opcoes);
      return () => null;
    },
  });
  const wrapper = mount(Casca);
  return { conversa, wrapper };
};

const chamadas = acao =>
  store.dispatch.mock.calls.filter(([nome]) => nome === acao);
const arquivo = (nome, tipo, tamanho = 1000) => {
  const f = new File(['x'], nome, { type: tipo });
  Object.defineProperty(f, 'size', { value: tamanho });
  return f;
};
const comThread = (id = 7, agentId = 90) => {
  store.state['autonomiaBuildThreads/getThread'] = { id, agent_id: agentId };
};
const respondeu = vezes => {
  store.state['autonomiaBuildThreads/getMessages'] = Array.from(
    { length: vezes },
    (_, i) => [
      { role: 'assistant', content: `Pergunta ${i}` },
      { role: 'user', content: `Resposta ${i}` },
    ]
  ).flat();
};

describe('useConversaDeCriacao', () => {
  beforeEach(() => prepararStore());
  afterEach(() => vi.useRealTimers());

  it('#3202: flags the out-of-credit key only on a failed turn with that code', () => {
    const { conversa } = montar();
    expect(conversa.semCredito.value).toBe(false);

    store.state['autonomiaBuildThreads/getStatus'] = 'failed';
    store.state['autonomiaBuildThreads/getThreadState'] = {
      error: 'ia_sem_credito',
    };
    expect(conversa.semCredito.value).toBe(true);
    expect(conversa.falhou.value).toBe(true);

    store.state['autonomiaBuildThreads/getThreadState'] = {
      error: 'build_error',
    };
    expect(conversa.semCredito.value).toBe(false);

    store.state['autonomiaBuildThreads/getStatus'] = 'processing';
    store.state['autonomiaBuildThreads/getThreadState'] = {
      error: 'ia_sem_credito',
    };
    expect(conversa.semCredito.value).toBe(false);
  });

  it('opens the Builder with only the model, so the AI speaks first (no message)', () => {
    const { conversa } = montar({ modelo: 'sdr' });
    conversa.comecar();

    expect(store.dispatch).toHaveBeenCalledWith('autonomiaBuildThreads/start', {
      type: 'sdr',
      actuation: 'external',
      with_knowledge: true,
    });
    expect(chamadas('autonomiaBuildThreads/start')[0][1]).not.toHaveProperty(
      'message'
    );
  });

  it('opens the Builder as a team copilot when asked (#1494)', async () => {
    const { conversa } = montar({ modelo: 'custom', atuacao: 'internal' });
    conversa.comecar();
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaBuildThreads/start', {
      type: 'custom',
      actuation: 'internal',
      with_knowledge: true,
    });

    // O primeiro turno, se a abertura falhou, também vai como copiloto.
    await conversa.enviar({ texto: 'Resumir conversas' });
    expect(chamadas('autonomiaBuildThreads/start')[1][1]).toEqual({
      type: 'custom',
      actuation: 'internal',
      with_knowledge: true,
      message: 'Resumir conversas',
    });
  });

  it('continues a draft that already has an instruction straight into the test, without opening a thread', async () => {
    const { conversa } = montar();
    await conversa.continuar({ id: 4, name: 'Lia', has_instruction: true });

    expect(chamadas('autonomiaBuildThreads/start')).toHaveLength(0);
    expect(conversa.fechada.value).toBe(true);
    expect(conversa.agenteId.value).toBe(4);
    expect(conversa.falas.value.map(f => f.texto)).toEqual([
      'AGENTS.JORNADA.CRIAR.CONTE.CONTINUAR',
      'AGENTS.JORNADA.CRIAR.CONTE.FECHOU',
    ]);
  });

  it('continues a draft without instruction by reopening the Builder tied to it', async () => {
    const { conversa } = montar();
    await conversa.continuar({ id: 4, name: 'Lia', has_instruction: false });

    expect(store.dispatch).toHaveBeenCalledWith('autonomiaBuildThreads/start', {
      agentId: 4,
    });
    expect(conversa.fechada.value).toBe(false);
  });

  it('sends a typed answer as the next turn of the open thread', async () => {
    comThread();
    const { conversa } = montar();
    await conversa.enviar({ texto: ' Loja de roupas ' });

    expect(store.dispatch).toHaveBeenCalledWith('autonomiaBuildThreads/send', {
      threadId: 7,
      content: 'Loja de roupas',
      extra: {},
    });
  });

  // #2881 — agente pronto por ramo: a tela faz a primeira pergunta e a conversa abre com a resposta, levando o modelo.
  it('with a line-of-insurance model, the screen speaks first and the thread opens with the answer, carrying `modelo`', async () => {
    const { conversa } = montar({ modelo: 'sdr', ramo: 'seguro_garantia' });
    conversa.comecarComFala('Qual é o nome da sua corretora?');

    expect(store.dispatch).not.toHaveBeenCalled();
    expect(conversa.falas.value).toEqual([
      {
        de: 'assistente',
        texto: 'Qual é o nome da sua corretora?',
        chave: 't0',
      },
    ]);

    await conversa.enviar({ texto: 'Horizonte Seguros' });

    expect(chamadas('autonomiaBuildThreads/start')).toEqual([
      [
        'autonomiaBuildThreads/start',
        {
          type: 'sdr',
          actuation: 'external',
          with_knowledge: true,
          modelo: 'seguro_garantia',
          message: 'Horizonte Seguros',
        },
      ],
    ]);
  });

  it('without a line-of-insurance model, the opening never carries `modelo`', () => {
    const { conversa } = montar({ modelo: 'sdr' });
    conversa.comecar();

    expect(chamadas('autonomiaBuildThreads/start')[0][1]).not.toHaveProperty(
      'modelo'
    );
  });

  it('reopens the thread with the message when the first start had failed', async () => {
    const { conversa } = montar({ modelo: 'reception' });
    await conversa.enviar({ texto: 'Oi' });

    expect(store.dispatch).toHaveBeenCalledWith('autonomiaBuildThreads/start', {
      type: 'reception',
      actuation: 'external',
      with_knowledge: true,
      message: 'Oi',
    });
  });

  it('does not send while the AI is still answering, and says why', async () => {
    comThread();
    store.state['autonomiaBuildThreads/getStatus'] = 'processing';
    const { conversa } = montar();
    const enviou = await conversa.enviar({ texto: 'Oi' });

    expect(enviou).toBe(false);
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(0);
    expect(conversa.aviso.value).toBe('espere');
  });

  it('turns a 409 (build in progress) into the same "wait" notice, without an error card', async () => {
    comThread();
    store.dispatch.mockImplementation(async acao => {
      if (acao === 'autonomiaBuildThreads/send') {
        throw Object.assign(new Error('409'), { response: { status: 409 } });
      }
      return null;
    });
    const { conversa } = montar();
    const aceito = await conversa.enviar({ texto: 'Oi' });

    expect(conversa.aviso.value).toBe('espere');
    expect(conversa.falhou.value).toBe(false);
    // A tela devolve o texto ao campo: o turno não entrou.
    expect(aceito).toBe(false);
  });

  it('does not send a second turn while the photos of the first are still uploading', async () => {
    comThread();
    let subir;
    fotos.upload.mockReturnValue(
      new Promise(resolve => {
        subir = resolve;
      })
    );
    const { conversa } = montar();
    const primeiro = conversa.enviar({
      texto: 'Minha vitrine',
      anexos: [arquivo('v.png', 'image/png')],
    });
    expect(conversa.pensando.value).toBe(true);
    const segundo = await conversa.enviar({ texto: 'Outra coisa' });

    expect(segundo).toBe(false);
    expect(conversa.aviso.value).toBe('espere');
    subir({ data: { signed_id: 'img-1' } });
    await primeiro;
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(1);
    expect(conversa.pensando.value).toBe(false);
  });

  it('keeps a file in line until the draft exists, then sends it to the knowledge base', async () => {
    const { conversa } = montar();
    await conversa.enviar({
      anexos: [arquivo('tabela.pdf', 'application/pdf')],
    });

    expect(chamadas('autonomiaSources/create')).toHaveLength(0);
    expect(conversa.estadoDoMaterial(conversa.materiais.value[0])).toBe('fila');
    // Nada vai para o Construtor: arquivo sozinho não é turno.
    expect(chamadas('autonomiaBuildThreads/start')).toHaveLength(0);

    store.dispatch.mockImplementation(async acao =>
      acao === 'autonomiaSources/create' ? { id: 31 } : null
    );
    comThread(7, 90);
    await nextTick();
    await flushPromises();

    expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/create', {
      agentId: 90,
      descriptor: { file: expect.any(File), kind: 'knowledge' },
    });
    expect(conversa.materiais.value[0].fonteId).toBe(31);
  });

  // #2489 (1): o turno saía antes do arquivo chegar à base, e o Construtor dizia que o material "não apareceu".
  it('with a draft, sends the turn only after the file reached the knowledge base', async () => {
    comThread(7, 90);
    let criar;
    store.dispatch.mockImplementation(acao =>
      acao === 'autonomiaSources/create'
        ? new Promise(resolve => {
            criar = resolve;
          })
        : Promise.resolve(null)
    );
    const { conversa } = montar();
    const envio = conversa.enviar({
      texto: 'Segue a tabela',
      anexos: [arquivo('tabela.pdf', 'application/pdf')],
    });
    await flushPromises();

    expect(chamadas('autonomiaSources/create')).toHaveLength(1);
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(0);
    expect(conversa.pensando.value).toBe(true);

    criar({ id: 31 });
    expect(await envio).toBe(true);
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(1);
    expect(chamadas('autonomiaBuildThreads/send')[0][1].extra).toEqual({});
    expect(conversa.materiais.value[0].fonteId).toBe(31);
  });

  it('with a draft, does not send the turn when the file failed to upload (the material shows it)', async () => {
    comThread(7, 90);
    store.dispatch.mockImplementation(acao =>
      acao === 'autonomiaSources/create'
        ? Promise.reject(new Error('500'))
        : Promise.resolve(null)
    );
    const { conversa } = montar();
    const entrou = await conversa.enviar({
      texto: 'Segue a tabela',
      anexos: [arquivo('tabela.pdf', 'application/pdf')],
    });

    expect(entrou).toBe(false);
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(0);
    expect(conversa.estadoDoMaterial(conversa.materiais.value[0])).toBe(
      'atencao'
    );
    expect(conversa.pensando.value).toBe(false);
  });

  // Revisão do #2489: o turno espera TODA subida em andamento, não só a dos anexos deste envio.
  const createPendente = () => {
    const controle = {};
    store.dispatch.mockImplementation(acao =>
      acao === 'autonomiaSources/create'
        ? new Promise((resolve, reject) => {
            controle.resolver = resolve;
            controle.falhar = reject;
          })
        : Promise.resolve(null)
    );
    return controle;
  };

  it('a file queued in the first turn: the second turn waits for its upload once the draft exists', async () => {
    const { conversa } = montar();
    await conversa.enviar({
      texto: 'Vendo seguro viagem',
      anexos: [arquivo('tabela.pdf', 'application/pdf')],
    });
    const create = createPendente();
    comThread(7, 90);
    await nextTick();
    await flushPromises();
    expect(chamadas('autonomiaSources/create')).toHaveLength(1);

    const envio = conversa.enviar({ texto: 'Atendo de seg a sex' });
    await flushPromises();
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(0);
    expect(conversa.pensando.value).toBe(true);

    create.resolver({ id: 31 });
    expect(await envio).toBe(true);
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(1);
    expect(chamadas('autonomiaBuildThreads/send')[0][1].extra).toEqual({});
  });

  it('a file attached by the clip with a draft: the next turn waits for its upload', async () => {
    comThread(7, 90);
    const create = createPendente();
    const { conversa } = montar();
    conversa.anexarArquivo(arquivo('tabela.pdf', 'application/pdf'));
    await flushPromises();

    const envio = conversa.enviar({ texto: 'Segue a tabela' });
    await flushPromises();
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(0);

    create.resolver({ id: 31 });
    expect(await envio).toBe(true);
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(1);
  });

  it('a queued file that fails to upload keeps the second turn from going', async () => {
    const { conversa } = montar();
    await conversa.enviar({
      texto: 'Vendo seguro viagem',
      anexos: [arquivo('tabela.pdf', 'application/pdf')],
    });
    const create = createPendente();
    comThread(7, 90);
    await nextTick();
    await flushPromises();

    const envio = conversa.enviar({ texto: 'Atendo de seg a sex' });
    await flushPromises();
    create.falhar(new Error('500'));

    expect(await envio).toBe(false);
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(0);
    expect(conversa.estadoDoMaterial(conversa.materiais.value[0])).toBe(
      'atencao'
    );
    expect(conversa.pensando.value).toBe(false);
    expect(conversa.falhaAoSubir.value).toEqual({ nome: 'tabela.pdf' });
  });

  it('an old failed upload does not hold the next turn, and the notice clears on the next send', async () => {
    comThread(7, 90);
    const create = createPendente();
    const { conversa } = montar();
    const primeiro = conversa.enviar({
      texto: 'Segue a tabela',
      anexos: [arquivo('tabela.pdf', 'application/pdf')],
    });
    await flushPromises();
    create.falhar(new Error('500'));
    expect(await primeiro).toBe(false);
    expect(conversa.falhaAoSubir.value).toEqual({ nome: 'tabela.pdf' });

    expect(await conversa.enviar({ texto: 'Sigo sem a tabela' })).toBe(true);
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(1);
    expect(conversa.falhaAoSubir.value).toBeNull();
  });

  it('removing the material clears the notice', async () => {
    comThread(7, 90);
    const create = createPendente();
    const { conversa } = montar();
    const envio = conversa.enviar({
      texto: 'Segue a tabela',
      anexos: [arquivo('tabela.pdf', 'application/pdf')],
    });
    await flushPromises();
    create.falhar(new Error('500'));
    await envio;

    await conversa.tirar(conversa.materiais.value[0]);
    expect(conversa.falhaAoSubir.value).toBeNull();
  });

  it('a hung upload: after the deadline the turn goes, naming what is still on the way', async () => {
    vi.useFakeTimers();
    comThread(7, 90);
    createPendente();
    const { conversa } = montar();
    const envio = conversa.enviar({
      texto: 'Segue a tabela',
      anexos: [arquivo('tabela.pdf', 'application/pdf')],
    });
    await vi.advanceTimersByTimeAsync(PRAZO_DAS_SUBIDAS_MS - 1);
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(0);
    expect(conversa.pensando.value).toBe(true);

    await vi.advanceTimersByTimeAsync(1);
    expect(await envio).toBe(true);
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(1);
    expect(chamadas('autonomiaBuildThreads/send')[0][1].extra).toEqual({
      materiais_a_caminho: ['tabela.pdf'],
    });
    expect(conversa.falhaAoSubir.value).toBeNull();
  });

  // Revisão do #2489: sair da tela limpa a store; o turno que esperava não pode abrir conversa nova.
  it('leaving the screen during the wait sends nothing (no new conversation, no orphan draft)', async () => {
    comThread(7, 90);
    const create = createPendente();
    const { conversa, wrapper } = montar();
    const envio = conversa.enviar({
      texto: 'Segue a tabela',
      anexos: [arquivo('tabela.pdf', 'application/pdf')],
    });
    await flushPromises();

    wrapper.unmount();
    // O RESET da store, como na tela de verdade: a conversa some.
    store.state['autonomiaBuildThreads/getThread'] = null;
    create.resolver({ id: 31 });

    expect(await envio).toBe(false);
    expect(chamadas('autonomiaBuildThreads/start')).toHaveLength(0);
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(0);
  });

  it('a site waiting for the draft goes on the turn by its full address (the reference it will have)', async () => {
    const { conversa } = montar();
    conversa.anexarSite('https://www.loja.com.br/precos');
    await conversa.enviar({ texto: 'Os preços estão no site' });

    const [, inicio] = chamadas('autonomiaBuildThreads/start')[0];
    expect(inicio.materiais_a_caminho).toEqual([
      'https://www.loja.com.br/precos',
    ]);
    expect(conversa.materiais.value[0].nome).toBe('www.loja.com.br/precos');
  });

  it('before the draft exists, the turn says which files are on the way', async () => {
    const { conversa } = montar();
    await conversa.enviar({
      texto: 'Vendo seguro viagem',
      anexos: [
        arquivo('tabela.pdf', 'application/pdf'),
        arquivo('foto.png', 'image/png'),
      ],
    });

    const [, inicio] = chamadas('autonomiaBuildThreads/start')[0];
    expect(inicio.message).toBe('Vendo seguro viagem');
    expect(inicio.materiais_a_caminho).toEqual(['tabela.pdf']);
    expect(chamadas('autonomiaSources/create')).toHaveLength(0);
  });

  it('on the open thread without a draft yet, the turn also says which files are on the way', async () => {
    store.state['autonomiaBuildThreads/getThread'] = { id: 7, agent_id: null };
    const { conversa } = montar();
    await conversa.enviar({
      texto: 'Segue a tabela',
      anexos: [arquivo('tabela.pdf', 'application/pdf')],
    });

    expect(chamadas('autonomiaBuildThreads/send')[0][1].extra).toEqual({
      materiais_a_caminho: ['tabela.pdf'],
    });
  });

  it('refuses a file over its limit before uploading it', async () => {
    comThread();
    const { conversa } = montar();
    await conversa.enviar({
      anexos: [arquivo('catalogo.pdf', 'application/pdf', 51 * 1024 * 1024)],
    });

    expect(chamadas('autonomiaSources/create')).toHaveLength(0);
    expect(conversa.estadoDoMaterial(conversa.materiais.value[0])).toBe(
      'grande'
    );
  });

  it('reads the material state from the knowledge base', async () => {
    comThread();
    store.dispatch.mockImplementation(async acao =>
      acao === 'autonomiaSources/create' ? { id: 31 } : null
    );
    const { conversa } = montar();
    await conversa.enviar({ anexos: [arquivo('t.pdf', 'application/pdf')] });
    await flushPromises();
    const material = () => conversa.materiais.value[0];

    expect(conversa.estadoDoMaterial(material())).toBe('lendo');
    store.state['autonomiaSources/getSources'] = [
      { id: 31, status: 'ready', review: { status: 'accepted' } },
    ];
    expect(conversa.estadoDoMaterial(material())).toBe('pronto');
    store.state['autonomiaSources/getSources'] = [
      { id: 31, status: 'ready', review: { status: 'needs_resend' } },
    ];
    expect(conversa.estadoDoMaterial(material())).toBe('atencao');
  });

  it('with Fase 2, a material is only ready after the review approves it (#1426)', async () => {
    prepararStore({
      getCurrentAccountId: 1,
      'accounts/getAccount': () => ({ autonomia_agents_fase2: true }),
    });
    comThread();
    store.dispatch.mockImplementation(async acao =>
      acao === 'autonomiaSources/create' ? { id: 31 } : null
    );
    const { conversa } = montar();
    await conversa.enviar({ anexos: [arquivo('t.pdf', 'application/pdf')] });
    await flushPromises();
    const material = () => conversa.materiais.value[0];

    store.state['autonomiaSources/getSources'] = [
      { id: 31, status: 'ready', review: { status: 'needs_review' } },
    ];
    expect(conversa.estadoDoMaterial(material())).toBe('lendo');
    store.state['autonomiaSources/getSources'] = [
      {
        id: 31,
        status: 'ready',
        review: { status: 'accepted', reviewed_at: '2026-10-19T10:00:00Z' },
      },
    ];
    expect(conversa.estadoDoMaterial(material())).toBe('pronto');
    store.state['autonomiaSources/getSources'] = [{ id: 31, status: 'failed' }];
    expect(conversa.estadoDoMaterial(material())).toBe('atencao');
  });

  it('keeps the last known state of a material while the knowledge base reloads (no blinking)', async () => {
    comThread();
    store.dispatch.mockImplementation(async acao =>
      acao === 'autonomiaSources/create' ? { id: 31 } : null
    );
    const { conversa } = montar();
    await conversa.enviar({ anexos: [arquivo('t.pdf', 'application/pdf')] });
    await flushPromises();
    const material = () => conversa.materiais.value[0];

    store.state['autonomiaSources/getSources'] = [
      { id: 31, status: 'ready', review: { status: 'accepted' } },
    ];
    expect(conversa.estadoDoMaterial(material())).toBe('pronto');
    // A store esvazia a lista a cada leitura antes de a resposta chegar.
    store.state['autonomiaSources/getSources'] = [];
    expect(conversa.estadoDoMaterial(material())).toBe('pronto');
  });

  it('sends photos with the turn (builder_images), never to the knowledge base', async () => {
    comThread();
    fotos.upload.mockResolvedValue({ data: { signed_id: 'img-1' } });
    const { conversa } = montar();
    await conversa.enviar({
      texto: 'Minha tabela',
      anexos: [arquivo('t.png', 'image/png')],
    });

    expect(chamadas('autonomiaSources/create')).toHaveLength(0);
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaBuildThreads/send', {
      threadId: 7,
      content: 'Minha tabela',
      extra: { image_signed_ids: ['img-1'] },
    });
    expect(conversa.estadoDoMaterial(conversa.materiais.value[0])).toBe(
      'pronto'
    );
  });

  it('gives a photo with no text a short turn of its own', async () => {
    comThread();
    fotos.upload.mockResolvedValue({ data: { signed_id: 'img-2' } });
    const { conversa } = montar();
    await conversa.enviar({ anexos: [arquivo('t.png', 'image/png')] });

    expect(chamadas('autonomiaBuildThreads/send')[0][1].content).toBe(
      'AGENTS.JORNADA.CRIAR.CONTE.FOTO'
    );
  });

  // Ordem real da store no onSettled: SET_PHASE('reviewing') e, depois do GET do agente, SET_AGENT.
  it('closes when the Builder generates the agent, and counts one update per new close (real store order)', async () => {
    comThread(7, 90);
    const { conversa } = montar();
    store.state['autonomiaBuildThreads/getPhase'] = 'reviewing';
    await nextTick();
    store.state['autonomiaBuildThreads/getAgent'] = { id: 90, name: 'Duda' };
    await nextTick();
    expect(conversa.fechada.value).toBe(true);
    expect(conversa.atualizacoes.value).toBe(0);

    store.state['autonomiaBuildThreads/getPhase'] = 'interviewing';
    await nextTick();
    store.state['autonomiaBuildThreads/getPhase'] = 'reviewing';
    await nextTick();
    store.state['autonomiaBuildThreads/getAgent'] = { id: 90, name: 'Duda' };
    await nextTick();
    expect(conversa.atualizacoes.value).toBe(1);
  });

  it('closes even when the store could not read the agent, and reads it apart', async () => {
    comThread(7, 90);
    const { conversa } = montar();
    // onSettled: fase reviewing; o autonomiaAgents/show falhou e o SET_AGENT nunca vem.
    store.state['autonomiaBuildThreads/getPhase'] = 'reviewing';
    await nextTick();

    expect(conversa.fechada.value).toBe(true);
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/show', 90);
  });

  it('"Test now" force-closes only after two answers, with the language-independent signal', async () => {
    comThread();
    respondeu(1);
    const { conversa } = montar();
    expect(conversa.podeTestarAgora.value).toBe(false);
    conversa.testarAgora();
    expect(chamadas('autonomiaBuildThreads/completeMaterials')).toHaveLength(0);

    respondeu(2);
    await nextTick();
    conversa.testarAgora();
    expect(store.dispatch).toHaveBeenCalledWith(
      'autonomiaBuildThreads/completeMaterials',
      { threadId: 7, content: 'AGENTS.BUILDER.FINALIZE_SIGNAL' }
    );
    expect(conversa.podeTestarAgora.value).toBe(false);
  });

  it('does not offer "Test now" while the AI is still answering (it would get a 409)', () => {
    comThread();
    respondeu(2);
    store.state['autonomiaBuildThreads/getStatus'] = 'processing';
    const { conversa } = montar();
    expect(conversa.podeTestarAgora.value).toBe(false);
  });

  it('retries a failed build through the retry endpoint, and falls back to polling', async () => {
    comThread();
    store.state['autonomiaBuildThreads/getError'] = 'failed';
    store.dispatch.mockImplementation(async acao => {
      if (acao === 'autonomiaBuildThreads/retry') throw new Error('422');
      return null;
    });
    const { conversa } = montar();
    await conversa.tentarDeNovo();

    expect(store.commit).toHaveBeenCalledWith(
      'autonomiaBuildThreads/SET_ERROR',
      null
    );
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaBuildThreads/poll', {
      threadId: 7,
    });
  });

  it('resends the turn that failed to send, with the same text and photos (never retries the build)', async () => {
    comThread();
    fotos.upload.mockResolvedValue({ data: { signed_id: 'img-1' } });
    let vezes = 0;
    store.dispatch.mockImplementation(async (acao, dados) => {
      if (acao !== 'autonomiaBuildThreads/send') return null;
      vezes += 1;
      if (vezes > 1) return null;
      // Como a store: o eco fica na conversa e o erro vira 'send'.
      store.state['autonomiaBuildThreads/getMessages'] = [
        { role: 'user', content: dados.content, local: true },
      ];
      store.state['autonomiaBuildThreads/getError'] = 'send';
      throw new Error('500');
    });
    const { conversa } = montar();
    await conversa.enviar({
      texto: 'Minha tabela',
      anexos: [arquivo('t.png', 'image/png')],
    });
    expect(conversa.falhou.value).toBe(true);
    await conversa.tentarDeNovo();

    expect(chamadas('autonomiaBuildThreads/retry')).toHaveLength(0);
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(2);
    // O eco já está na tela: não repete o balão.
    expect(chamadas('autonomiaBuildThreads/send')[1][1]).toEqual({
      threadId: 7,
      content: 'Minha tabela',
      extra: { image_signed_ids: ['img-1'] },
      echo: false,
    });
    expect(fotos.upload).toHaveBeenCalledTimes(1);
  });

  it('reopens a first turn that failed with the same message and photos', async () => {
    fotos.upload.mockResolvedValue({ data: { signed_id: 'img-1' } });
    let vezes = 0;
    store.dispatch.mockImplementation(async acao => {
      if (acao !== 'autonomiaBuildThreads/start') return null;
      vezes += 1;
      if (vezes > 1) return null;
      store.state['autonomiaBuildThreads/getError'] = 'send';
      throw new Error('500');
    });
    const { conversa } = montar({ modelo: 'sdr' });
    await conversa.enviar({
      texto: 'Vendo bolos',
      anexos: [arquivo('b.png', 'image/png')],
    });
    await conversa.tentarDeNovo();

    expect(chamadas('autonomiaBuildThreads/start')[1][1]).toEqual({
      type: 'sdr',
      actuation: 'external',
      with_knowledge: true,
      message: 'Vendo bolos',
      image_signed_ids: ['img-1'],
    });
  });

  it('retries a start that never opened by opening it again', async () => {
    const { conversa } = montar({ modelo: 'support' });
    await conversa.tentarDeNovo();
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaBuildThreads/start', {
      type: 'support',
      actuation: 'external',
      with_knowledge: true,
    });
  });

  it('shows "taking longer than usual" after a minute thinking', async () => {
    vi.useFakeTimers();
    comThread();
    const { conversa } = montar();
    store.state['autonomiaBuildThreads/getStatus'] = 'processing';
    await nextTick();
    vi.advanceTimersByTime(ESPERA_DEMORANDO_MS - 1);
    expect(conversa.demorando.value).toBe(false);
    vi.advanceTimersByTime(1);
    expect(conversa.demorando.value).toBe(true);

    store.state['autonomiaBuildThreads/getStatus'] = 'ready';
    await nextTick();
    expect(conversa.demorando.value).toBe(false);
    vi.useRealTimers();
  });

  // #2489 — a geração parada além do prazo do servidor (5 min) vira o cartão "Tentar de novo", em vez de 30 min de
  // "Pensando…" que só a recarga resolvia. O aviso fica no composable: o status da store não é forjado.
  describe('prazo da geração (#2489)', () => {
    const processando = async () => {
      store.state['autonomiaBuildThreads/getStatus'] = 'processing';
      await nextTick();
    };

    beforeEach(() => {
      vi.useFakeTimers();
      comThread();
    });

    it('offers to try again after the server window, without touching the store status', async () => {
      const { conversa } = montar();
      await processando();

      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS - 1);
      await nextTick();
      expect(conversa.falhou.value).toBe(false);
      expect(conversa.pensando.value).toBe(true);

      vi.advanceTimersByTime(1);
      await nextTick();
      expect(conversa.falhou.value).toBe(true);
      expect(conversa.pensando.value).toBe(false);
      expect(store.commit).not.toHaveBeenCalledWith(
        'autonomiaBuildThreads/SET_STATUS',
        'failed'
      );
      expect(chamadas('autonomiaBuildThreads/stopPolling')).toHaveLength(0);

      await conversa.tentarDeNovo();
      expect(store.dispatch).toHaveBeenCalledWith(
        'autonomiaBuildThreads/retry',
        {
          threadId: 7,
        }
      );
      expect(conversa.falhou.value).toBe(false);
      expect(conversa.pensando.value).toBe(true);

      // Ainda viva no servidor: um prazo novo, e o aviso volta se ela continuar parada.
      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS);
      await nextTick();
      expect(conversa.falhou.value).toBe(true);
    });

    it('goes back to waiting right away when the server refuses the retry (still alive or already done)', async () => {
      const { conversa } = montar();
      await processando();
      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS);
      await nextTick();
      store.dispatch.mockImplementation(nome =>
        nome === 'autonomiaBuildThreads/retry'
          ? Promise.reject(new Error('409'))
          : Promise.resolve(null)
      );

      await conversa.tentarDeNovo();
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith(
        'autonomiaBuildThreads/poll',
        {
          threadId: 7,
          delay: 0,
        }
      );
      expect(conversa.pensando.value).toBe(true);
    });

    it('a new turn after the window holds the field and counts a new window (status stays processing)', async () => {
      const { conversa } = montar();
      await processando();
      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS);
      await nextTick();
      expect(conversa.falhou.value).toBe(true);

      store.state['autonomiaBuildThreads/getUIFlags'] = {
        creating: false,
        sending: true,
      };
      await nextTick();
      expect(conversa.falhou.value).toBe(false);
      expect(conversa.pensando.value).toBe(true);

      store.state['autonomiaBuildThreads/getUIFlags'] = {
        creating: false,
        sending: false,
      };
      await nextTick();
      expect(conversa.pensando.value).toBe(true);
      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS - 1);
      await nextTick();
      expect(conversa.falhou.value).toBe(false);
      vi.advanceTimersByTime(1);
      await nextTick();
      expect(conversa.falhou.value).toBe(true);
    });

    it('drops the warning when the answer arrives after the window', async () => {
      const { conversa } = montar();
      await processando();
      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS);
      await nextTick();
      expect(conversa.falhou.value).toBe(true);

      store.state['autonomiaBuildThreads/getStatus'] = 'ready';
      await nextTick();
      expect(conversa.falhou.value).toBe(false);
      expect(conversa.pensando.value).toBe(false);
    });

    it('counts from when the generation starts, not from the upload or the send', async () => {
      const { conversa } = montar();
      store.state['autonomiaBuildThreads/getUIFlags'] = {
        creating: false,
        sending: true,
      };
      await nextTick();
      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS);
      await nextTick();
      expect(conversa.falhou.value).toBe(false);

      store.state['autonomiaBuildThreads/getUIFlags'] = {
        creating: false,
        sending: false,
      };
      await processando();
      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS - 1);
      await nextTick();
      expect(conversa.falhou.value).toBe(false);
      vi.advanceTimersByTime(1);
      await nextTick();
      expect(conversa.falhou.value).toBe(true);
    });

    it('does not warn when the answer arrives in time', async () => {
      const { conversa } = montar();
      await processando();
      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS - 1000);
      store.state['autonomiaBuildThreads/getStatus'] = 'ready';
      await nextTick();
      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS);
      await nextTick();
      expect(conversa.falhou.value).toBe(false);
    });

    it('sends one retry when "Try again" is clicked twice before the answer', async () => {
      const { conversa } = montar();
      await processando();
      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS);
      await nextTick();
      let responder;
      store.dispatch.mockImplementation(nome =>
        nome === 'autonomiaBuildThreads/retry'
          ? new Promise(resolve => {
              responder = resolve;
            })
          : Promise.resolve(null)
      );

      const primeira = conversa.tentarDeNovo();
      const segunda = conversa.tentarDeNovo();
      expect(segunda).toBe(primeira);
      expect(chamadas('autonomiaBuildThreads/retry')).toHaveLength(1);
      expect(store.commit).not.toHaveBeenCalledWith(
        'autonomiaBuildThreads/SET_ERROR',
        null
      );

      responder(null);
      await flushPromises();
      conversa.tentarDeNovo();
      expect(chamadas('autonomiaBuildThreads/retry')).toHaveLength(2);
    });

    it('leaves no timer behind when the screen leaves during the generation', async () => {
      const { conversa, wrapper } = montar();
      await processando();
      expect(vi.getTimerCount()).toBeGreaterThan(0);

      wrapper.unmount();
      expect(vi.getTimerCount()).toBe(0);
      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS);
      await nextTick();
      expect(conversa.falhou.value).toBe(false);
    });

    it('clears the window and the warning when the thread changes (status back to empty)', async () => {
      const { conversa } = montar();
      await processando();
      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS);
      await nextTick();
      expect(conversa.falhou.value).toBe(true);

      comThread(8);
      store.state['autonomiaBuildThreads/getStatus'] = null;
      await nextTick();
      expect(conversa.falhou.value).toBe(false);

      // Uma geração que sai antes do prazo não deixa o relógio dela para trás.
      await processando();
      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS - 1);
      store.state['autonomiaBuildThreads/getStatus'] = null;
      await nextTick();
      vi.advanceTimersByTime(PRAZO_DA_RESPOSTA_MS);
      await nextTick();
      expect(conversa.falhou.value).toBe(false);
      expect(vi.getTimerCount()).toBe(0);
    });
  });

  it('stops polling and clears the stores when leaving', () => {
    const { wrapper } = montar();
    wrapper.unmount();

    expect(store.dispatch).toHaveBeenCalledWith(
      'autonomiaBuildThreads/stopPolling'
    );
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/stopPolling');
    expect(store.commit).toHaveBeenCalledWith('autonomiaBuildThreads/RESET');
    expect(store.commit).toHaveBeenCalledWith('autonomiaSources/SET', []);
  });

  // Direto na API, sem a store: a resposta não volta a ligar o poll nem a encher a store já limpa.
  it('closes on the server when leaving with two answers, so the draft keeps an instruction', () => {
    comThread();
    respondeu(2);
    const { wrapper } = montar();
    wrapper.unmount();
    expect(conversaApi.sendMessage).toHaveBeenCalledWith(
      7,
      'AGENTS.BUILDER.FINALIZE_SIGNAL',
      { force_close: true }
    );
    expect(chamadas('autonomiaBuildThreads/completeMaterials')).toHaveLength(0);
    expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(0);
  });

  it('does not touch the server when leaving early or after it closed', async () => {
    comThread();
    respondeu(1);
    const cedo = montar();
    cedo.wrapper.unmount();
    expect(chamadas('autonomiaBuildThreads/completeMaterials')).toHaveLength(0);

    respondeu(3);
    const fechou = montar();
    await fechou.conversa.continuar({ id: 4, has_instruction: true });
    fechou.wrapper.unmount();
    expect(chamadas('autonomiaBuildThreads/completeMaterials')).toHaveLength(0);
    expect(conversaApi.sendMessage).not.toHaveBeenCalled();
  });

  it('removes a material from the conversation and from the knowledge base', async () => {
    comThread();
    store.dispatch.mockImplementation(async acao =>
      acao === 'autonomiaSources/create' ? { id: 31 } : null
    );
    const { conversa } = montar();
    await conversa.enviar({ anexos: [arquivo('t.pdf', 'application/pdf')] });
    await flushPromises();
    conversa.tirar(conversa.materiais.value[0]);

    expect(conversa.materiais.value).toHaveLength(0);
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/remove', {
      agentId: 90,
      sourceId: 31,
    });
  });

  it('orders the conversation: front lines, turns and materials where they were sent', async () => {
    comThread();
    respondeu(1);
    store.dispatch.mockImplementation(async acao =>
      acao === 'autonomiaSources/create' ? { id: 31 } : null
    );
    const { conversa } = montar();
    await conversa.enviar({ anexos: [arquivo('t.pdf', 'application/pdf')] });
    expect(conversa.falas.value.map(f => f.de)).toEqual([
      'assistente',
      'voce',
      'material',
    ]);
  });

  // #1503 — a base de conhecimento da criação: a mesma lista do clipe, para a caixa do Conte.
  describe('base de conhecimento (#1503)', () => {
    const criarFonte = () => {
      let proxima = 40;
      store.dispatch.mockImplementation(async acao => {
        if (acao === 'autonomiaSources/create') {
          proxima += 1;
          return { id: proxima };
        }
        return null;
      });
    };

    it('the base holds files and websites from the clip, never photos', async () => {
      comThread();
      criarFonte();
      fotos.upload.mockResolvedValue({ data: { signed_id: 'img-1' } });
      const { conversa } = montar();
      await conversa.enviar({
        texto: 'Olha',
        anexos: [
          arquivo('tabela.pdf', 'application/pdf'),
          arquivo('vitrine.png', 'image/png'),
        ],
      });
      await flushPromises();
      expect(conversa.base.value.map(m => [m.nome, m.tipo])).toEqual([
        ['tabela.pdf', 'arquivo'],
      ]);
    });

    // #3532 — trocar um material com problema: o antigo só sai depois de o novo subir.
    it('replaces a material with a problem only after the new one went in', async () => {
      comThread();
      criarFonte();
      const { conversa } = montar();
      conversa.anexarSite('https://www.loja.com.br/precos');
      await flushPromises();
      const [antigo] = conversa.base.value;
      conversa.anexarArquivo(arquivo('Tabela.pdf', 'application/pdf'), antigo);
      await flushPromises();

      expect(chamadas('autonomiaSources/remove')).toEqual([
        ['autonomiaSources/remove', { agentId: 90, sourceId: 41 }],
      ]);
      expect(conversa.base.value.map(m => m.nome)).toEqual(['Tabela.pdf']);
    });

    it('keeps the old material when the new one does not go in', async () => {
      comThread();
      criarFonte();
      const { conversa } = montar();
      conversa.anexarSite('https://www.loja.com.br/precos');
      await flushPromises();
      const [antigo] = conversa.base.value;
      store.dispatch.mockRejectedValueOnce(new Error('422'));
      conversa.anexarSite('https://www.loja.com.br/tabela', antigo);
      await flushPromises();

      expect(chamadas('autonomiaSources/remove')).toHaveLength(0);
      expect(conversa.base.value).toHaveLength(2);
    });

    it('with the base full, takes the old material out first, or the server would refuse the new one', async () => {
      comThread();
      criarFonte();
      const { conversa } = montar();
      Array.from({ length: MAX_FONTES }, (_, i) =>
        conversa.anexarSite(`https://www.loja.com.br/p${i}`)
      );
      await flushPromises();
      const [antigo] = conversa.base.value;
      store.dispatch.mockClear();
      conversa.anexarSite('https://www.loja.com.br/tabela', antigo);
      await flushPromises();

      expect(store.dispatch.mock.calls.map(chamada => chamada[0])).toEqual([
        'autonomiaSources/remove',
        'autonomiaSources/create',
      ]);
      expect(conversa.base.value).toHaveLength(MAX_FONTES);
    });

    it('with the base full, the next turn waits for the swap (take out, then send) to finish', async () => {
      comThread();
      criarFonte();
      const { conversa } = montar();
      Array.from({ length: MAX_FONTES }, (_, i) =>
        conversa.anexarSite(`https://www.loja.com.br/p${i}`)
      );
      await flushPromises();
      const [antigo] = conversa.base.value;
      const create = createPendente();
      conversa.anexarSite('https://www.loja.com.br/tabela', antigo);
      const envio = conversa.enviar({ texto: 'Segue o site novo' });
      await flushPromises();
      expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(0);

      create.resolver({ id: 77 });
      expect(await envio).toBe(true);
      expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(1);
    });

    it('rereads the base when the reading by itself is due', async () => {
      comThread();
      const { conversa } = montar();
      conversa.continuar({ id: 90, name: 'Duda' });
      await flushPromises();
      vi.useFakeTimers();
      store.dispatch.mockClear();
      store.state['autonomiaSources/getSources'] = [
        {
          id: 41,
          status: 'failed',
          nova_leitura_em: new Date(Date.now() + 60 * 60 * 1000).toISOString(),
        },
      ];
      await nextTick();
      vi.advanceTimersByTime(60 * 60 * 1000);
      expect(chamadas('autonomiaSources/fetch')).toHaveLength(0);
      vi.advanceTimersByTime(61 * 1000);
      expect(chamadas('autonomiaSources/fetch')).toHaveLength(1);
    });

    it('a file sent by the box shows in the conversation too', async () => {
      comThread();
      respondeu(1);
      criarFonte();
      const { conversa } = montar();
      conversa.anexarArquivo(arquivo('Cardápio.pdf', 'application/pdf'));
      await flushPromises();

      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/create', {
        agentId: 90,
        descriptor: { file: expect.any(File), kind: 'knowledge' },
      });
      const naConversa = conversa.falas.value.filter(f => f.de === 'material');
      expect(naConversa).toHaveLength(1);
      expect(naConversa[0].material.nome).toBe('Cardápio.pdf');
      expect(conversa.base.value[0].fonteId).toBe(41);
      // Nada vai para o Construtor: o material não é turno.
      expect(chamadas('autonomiaBuildThreads/send')).toHaveLength(0);
    });

    it('a website sent by the box goes to the base as a link and shows in the conversation', async () => {
      comThread();
      criarFonte();
      const { conversa } = montar();
      conversa.anexarSite('https://www.loja.com.br/precos');
      await flushPromises();

      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/create', {
        agentId: 90,
        descriptor: {
          url: 'https://www.loja.com.br/precos',
          kind: 'knowledge',
        },
      });
      expect(conversa.base.value[0]).toMatchObject({
        nome: 'www.loja.com.br/precos',
        tipo: 'site',
        fonteId: 41,
      });
      expect(conversa.falas.value.some(f => f.material?.tipo === 'site')).toBe(
        true
      );
    });

    it('a website before the draft exists waits in line, then goes', async () => {
      const { conversa } = montar();
      conversa.anexarSite('https://loja.com.br/');
      expect(conversa.estadoDoMaterial(conversa.base.value[0])).toBe('fila');
      expect(chamadas('autonomiaSources/create')).toHaveLength(0);

      criarFonte();
      comThread(7, 90);
      await nextTick();
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/create', {
        agentId: 90,
        descriptor: { url: 'https://loja.com.br/', kind: 'knowledge' },
      });
      expect(conversa.base.value[0].nome).toBe('loja.com.br');
    });

    it('removing from the box removes from the conversation and from the base', async () => {
      comThread();
      criarFonte();
      const { conversa } = montar();
      conversa.anexarSite('https://loja.com.br/');
      await conversa.enviar({ anexos: [arquivo('t.pdf', 'application/pdf')] });
      await flushPromises();
      const site = conversa.base.value[0];
      conversa.tirar(site);

      expect(conversa.base.value.map(m => m.nome)).toEqual(['t.pdf']);
      expect(conversa.falas.value.some(f => f.material?.id === site.id)).toBe(
        false
      );
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/remove', {
        agentId: 90,
        sourceId: site.fonteId,
      });
    });

    it('removing a website still in line never reaches the server', async () => {
      const { conversa } = montar();
      conversa.anexarSite('https://loja.com.br/');
      conversa.tirar(conversa.base.value[0]);
      criarFonte();
      comThread(7, 90);
      await nextTick();
      await flushPromises();
      expect(chamadas('autonomiaSources/create')).toHaveLength(0);
      expect(conversa.base.value).toHaveLength(0);
    });

    it('a continued draft brings back what was already in the base, in the box only', async () => {
      store.dispatch.mockImplementation(async acao =>
        acao === 'autonomiaSources/fetch'
          ? [
              {
                id: 5,
                source_type: 'file',
                reference: 'Antigo.pdf',
                status: 'ready',
                review: { status: 'accepted' },
              },
              {
                id: 6,
                source_type: 'link',
                external_link: 'https://loja.com.br/',
                status: 'processing',
              },
              {
                id: 7,
                source_type: 'file',
                reference: 'foto.png',
                kind: 'media',
              },
            ]
          : null
      );
      const { conversa } = montar();
      await conversa.continuar({ id: 4, name: 'Lia', has_instruction: true });
      await flushPromises();

      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/fetch', {
        agentId: 4,
      });
      expect(conversa.base.value.map(m => [m.nome, m.tipo, m.fonteId])).toEqual(
        [
          ['Antigo.pdf', 'arquivo', 5],
          ['loja.com.br', 'site', 6],
        ]
      );
      expect(conversa.falas.value.some(f => f.de === 'material')).toBe(false);
    });

    it('says when the base of a continued draft could not be read, and reads it again', async () => {
      store.dispatch.mockImplementation(async acao => {
        if (acao === 'autonomiaSources/fetch') throw new Error('500');
        return null;
      });
      const { conversa } = montar();
      await conversa.continuar({ id: 4, name: 'Lia', has_instruction: true });
      await flushPromises();
      expect(conversa.erroDaBase.value).toBe(true);

      store.dispatch.mockImplementation(async acao =>
        acao === 'autonomiaSources/fetch'
          ? [{ id: 5, source_type: 'file', reference: 'Antigo.pdf' }]
          : null
      );
      await conversa.carregarBase();
      expect(conversa.erroDaBase.value).toBe(false);
      expect(conversa.base.value).toHaveLength(1);
      // Ler de novo não duplica o que já está na caixa.
      await conversa.carregarBase();
      expect(conversa.base.value).toHaveLength(1);
    });

    it('removing a file still uploading also removes it from the server when the upload ends', async () => {
      comThread();
      let terminar;
      store.dispatch.mockImplementation(acao =>
        acao === 'autonomiaSources/create'
          ? new Promise(resolve => {
              terminar = resolve;
            })
          : Promise.resolve(null)
      );
      const { conversa } = montar();
      conversa.anexarArquivo(arquivo('Cardápio.pdf', 'application/pdf'));
      conversa.tirar(conversa.base.value[0]);
      expect(chamadas('autonomiaSources/remove')).toHaveLength(0);

      terminar({ id: 77 });
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/remove', {
        agentId: 90,
        sourceId: 77,
      });
      expect(chamadas('autonomiaSources/remove')).toHaveLength(1);
      expect(conversa.base.value).toHaveLength(0);
      expect(conversa.falas.value.some(f => f.de === 'material')).toBe(false);
      expect(conversa.falhaAoTirar.value).toBeNull();
    });

    it('when the server does not remove an item, it comes back in place and the box is told', async () => {
      comThread();
      criarFonte();
      const { conversa } = montar();
      conversa.anexarArquivo(arquivo('A.pdf', 'application/pdf'));
      conversa.anexarArquivo(arquivo('B.pdf', 'application/pdf'));
      await flushPromises();
      const original = store.dispatch.getMockImplementation();
      store.dispatch.mockImplementation(async (acao, dados) => {
        if (acao === 'autonomiaSources/remove') throw new Error('500');
        return original(acao, dados);
      });

      await conversa.tirar(conversa.base.value[0]);
      expect(conversa.base.value.map(m => [m.nome, m.fonteId])).toEqual([
        ['A.pdf', 41],
        ['B.pdf', 42],
      ]);
      expect(conversa.falhaAoTirar.value).toEqual({ nome: 'A.pdf' });
      // Tentar de novo limpa o aviso.
      store.dispatch.mockImplementation(original);
      await conversa.tirar(conversa.base.value[0]);
      expect(conversa.falhaAoTirar.value).toBeNull();
      expect(conversa.base.value.map(m => m.nome)).toEqual(['B.pdf']);
    });

    it('when an item removed while uploading cannot leave the server, it comes back with a notice', async () => {
      comThread();
      let terminar;
      store.dispatch.mockImplementation(acao => {
        if (acao === 'autonomiaSources/create') {
          return new Promise(resolve => {
            terminar = resolve;
          });
        }
        if (acao === 'autonomiaSources/remove') {
          return Promise.reject(new Error('500'));
        }
        return Promise.resolve(null);
      });
      const { conversa } = montar();
      conversa.anexarArquivo(arquivo('Cardápio.pdf', 'application/pdf'));
      conversa.tirar(conversa.base.value[0]);
      expect(conversa.base.value).toHaveLength(0);

      terminar({ id: 77 });
      await flushPromises();
      expect(conversa.base.value).toHaveLength(1);
      expect(conversa.base.value[0]).toMatchObject({
        nome: 'Cardápio.pdf',
        fonteId: 77,
        estado: 'base',
      });
      expect(conversa.falhaAoTirar.value).toEqual({ nome: 'Cardápio.pdf' });
    });

    it('a base read in flight never brings back what was just removed', async () => {
      let responderLeitura;
      store.dispatch.mockImplementation(acao => {
        if (acao === 'autonomiaSources/fetch') {
          return new Promise(resolve => {
            responderLeitura = resolve;
          });
        }
        if (acao === 'autonomiaSources/create')
          return Promise.resolve({ id: 41 });
        return Promise.resolve(null);
      });
      const { conversa } = montar();
      comThread();
      conversa.anexarArquivo(arquivo('A.pdf', 'application/pdf'));
      await flushPromises();
      const leitura = conversa.carregarBase();
      await conversa.tirar(conversa.base.value[0]);
      responderLeitura([{ id: 41, source_type: 'pdf', reference: 'A.pdf' }]);
      await leitura;
      expect(conversa.base.value).toHaveLength(0);
    });

    it('the conversation clip also stops at the base limit, and says why', async () => {
      comThread();
      criarFonte();
      const { conversa } = montar();
      Array.from({ length: 30 }, (_, i) =>
        conversa.anexarArquivo(arquivo(`f${i}.pdf`, 'application/pdf'))
      );
      // Grande demais não ocupa vaga.
      await conversa.enviar({
        anexos: [arquivo('enorme.pdf', 'application/pdf', 51 * 1024 * 1024)],
      });
      await flushPromises();
      expect(chamadas('autonomiaSources/create')).toHaveLength(30);

      await conversa.enviar({
        anexos: [arquivo('mais.pdf', 'application/pdf')],
      });
      await flushPromises();
      expect(chamadas('autonomiaSources/create')).toHaveLength(30);
      const ultimo = conversa.base.value.at(-1);
      expect(ultimo.nome).toBe('mais.pdf');
      expect(conversa.estadoDoMaterial(ultimo)).toBe('limite');
    });

    it('reading the base twice at once, or while a file uploads, never duplicates it', async () => {
      let terminarCriar;
      store.dispatch.mockImplementation(acao => {
        if (acao === 'autonomiaSources/fetch') {
          return Promise.resolve([
            { id: 5, source_type: 'pdf', reference: 'Antigo.pdf' },
            { id: 77, source_type: 'pdf', reference: 'Novo.pdf' },
          ]);
        }
        if (acao === 'autonomiaSources/create') {
          return new Promise(resolve => {
            terminarCriar = resolve;
          });
        }
        return Promise.resolve(null);
      });
      const { conversa } = montar();
      await conversa.continuar({ id: 4, name: 'Lia', has_instruction: true });
      conversa.anexarArquivo(arquivo('Novo.pdf', 'application/pdf'));
      await Promise.all([conversa.carregarBase(), conversa.carregarBase()]);
      await flushPromises();
      expect(chamadas('autonomiaSources/fetch').length).toBeLessThanOrEqual(2);

      terminarCriar({ id: 77 });
      await flushPromises();
      expect(conversa.base.value.map(m => m.nome).sort()).toEqual([
        'Antigo.pdf',
        'Novo.pdf',
      ]);
      expect(conversa.base.value.filter(m => m.fonteId === 77)).toHaveLength(1);
    });

    it('the team copilot also has a base (#1494)', async () => {
      comThread();
      criarFonte();
      const { conversa } = montar({ modelo: 'custom', atuacao: 'internal' });
      conversa.anexarArquivo(
        arquivo('Manual da equipe.pdf', 'application/pdf')
      );
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith(
        'autonomiaSources/create',
        expect.objectContaining({ agentId: 90 })
      );
      expect(conversa.base.value).toHaveLength(1);
    });
  });
});
