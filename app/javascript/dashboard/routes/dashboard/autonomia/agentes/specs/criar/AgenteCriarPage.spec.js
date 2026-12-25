import { nextTick, reactive, ref } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import AgenteCriarPage from '../../pages/AgenteCriarPage.vue';
import BaseDaCriacao from '../../components/criar/BaseDaCriacao.vue';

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

const rota = vi.hoisted(() => ({ atual: null }));
const router = vi.hoisted(() => ({
  push: vi.fn(),
  replace: vi.fn(),
  resolve: vi.fn(destino => ({ href: `/app/${destino.name}` })),
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota.atual,
  useRouter: () => router,
}));

const tela = vi.hoisted(() => ({ celular: null }));
vi.mock('@vueuse/core', async original => ({
  ...(await original()),
  useMediaQuery: () => tela.celular,
}));

const alerta = vi.hoisted(() => vi.fn());
// `ferramentas` (#2881): a chave "Ferramentas dos agentes", quando o teste a separa da permissão de gerenciar.
const permissao = vi.hoisted(() => ({ gerenciar: true, ferramentas: null }));
vi.mock('dashboard/composables/useCanManage', async () => {
  const { computed } = await import('vue');
  return {
    useCanManage: () => computed(() => permissao.gerenciar),
    usePermissionGranted: () =>
      computed(() => permissao.ferramentas ?? permissao.gerenciar),
  };
});
vi.mock('dashboard/composables', () => ({ useAlert: alerta }));
// #2858 F3: o "Começar" inclui as prontas pela vitrine (a pessoa real, com a permissão dela).
const vitrine = vi.hoisted(() => ({
  carregar: vi.fn(),
  tem: vi.fn(() => false),
  incluir: vi.fn(),
  fontes: { value: ['fipe', 'cep'] },
  erro: { value: '' },
}));
vi.mock('../../vitrine/useVitrine', () => ({ useVitrine: () => vitrine }));
const prontasApi = vi.hoisted(() => ({ dispensar: vi.fn() }));
vi.mock('dashboard/api/autonomia/ferramentasProntas', () => ({
  default: prontasApi,
}));
vi.mock('../../composables/usePermissoesDaJornada', async () => {
  const { computed } = await import('vue');
  return {
    usePermissoesDaJornada: () => ({
      podeConectarCanal: computed(() => true),
      podeEscolherQuemRecebe: computed(() => true),
    }),
  };
});

const jornada = vi.hoisted(() => ({
  canaisOcupados: vi.fn(),
  semana: vi.fn(),
}));
vi.mock('dashboard/api/autonomia/jornada', () => ({ default: jornada }));
const canaisApi = vi.hoisted(() => ({
  get: vi.fn(),
  connect: vi.fn(),
  disconnect: vi.fn(),
}));
vi.mock('dashboard/api/autonomia/channels', () => ({ default: canaisApi }));
// Tema 14 (#1434): quem o ajudante ajuda (PUT /ajuda).
const agentesApi = vi.hoisted(() => ({
  getAjuda: vi.fn(),
  updateAjuda: vi.fn(),
}));
vi.mock('dashboard/api/autonomia/agents', () => ({ default: agentesApi }));
vi.mock('dashboard/api/autonomia/builderImages', () => ({
  default: { upload: vi.fn() },
}));

const passagemApi = vi.hoisted(() => ({ ler: vi.fn(), escolher: vi.fn() }));
vi.mock('dashboard/api/autonomia/passagem', () => ({ default: passagemApi }));

const L2 = [
  {
    inbox_id: 10,
    name: 'WhatsApp da Loja',
    channel_type: 'Channel::Whatsapp',
    occupied_by: null,
  },
  {
    inbox_id: 11,
    name: 'WhatsApp do Centro',
    channel_type: 'Channel::Whatsapp',
    occupied_by: { kind: 'agent', agent_id: 9, agent_name: 'Bia' },
  },
];

const AGENTE = {
  id: 90,
  name: 'Duda',
  status: 'draft',
  enabled: false,
  actuation: 'external',
  has_instruction: true,
  config: { response_window: 'always' },
};

let ordem = [];
// #1366: o POST do canal com `ativar` liga o agente no servidor; a releitura (show) depois devolve-o atendendo.
let ligadoNoServidor = false;
const prepararStore = ({ agente = AGENTE, falhaShow = false, teste } = {}) => {
  ligadoNoServidor = false;
  ordem = [];
  store.state = reactive({
    'autonomiaBuildThreads/getMessages': [],
    'autonomiaBuildThreads/getStatus': null,
    'autonomiaBuildThreads/getPhase': 'interviewing',
    'autonomiaBuildThreads/getError': null,
    'autonomiaBuildThreads/getThread': null,
    'autonomiaBuildThreads/getAgent': null,
    'autonomiaBuildThreads/getUIFlags': { creating: false, sending: false },
    'autonomiaSources/getSources': [],
    'autonomiaAgents/getRecords': [],
    'inboxes/getInboxes': [],
    getCurrentAccountId: 1,
    getCurrentUser: { accounts: [{ id: 1, permissions: ['administrator'] }] },
    'accounts/getAccount': () => ({ id: 1, name: 'Loja da Ana' }),
  });
  store.commit.mockReset();
  store.dispatch.mockReset();
  store.dispatch.mockImplementation(async (acao, dados) => {
    ordem.push(acao);
    if (acao === 'autonomiaBuildThreads/start') {
      store.state['autonomiaBuildThreads/getThread'] = {
        id: 7,
        agent_id: null,
      };
      store.state['autonomiaBuildThreads/getStatus'] = 'processing';
    }
    if (acao === 'autonomiaAgents/show') {
      if (falhaShow) throw new Error('500');
      const lido = ligadoNoServidor
        ? {
            ...agente,
            status: 'active',
            enabled: true,
            tem_onde_trabalhar: true,
          }
        : agente;
      store.state['autonomiaAgents/getRecords'] = [lido];
      return lido;
    }
    if (acao === 'autonomiaAgents/test') {
      if (teste instanceof Error) throw teste;
      return (
        teste || { reply: 'Abrimos sim, das 9h às 13h.', used_knowledge: [] }
      );
    }
    if (acao === 'autonomiaAgents/update') {
      store.state['autonomiaAgents/getRecords'] = store.state[
        'autonomiaAgents/getRecords'
      ].map(item => (item.id === dados.id ? { ...item, ...dados } : item));
      return null;
    }
    return null;
  });
};

// O Construtor gerou o agente (fase reviewing), como a store faz no onSettled.
const conversaFecha = () => {
  store.state['autonomiaBuildThreads/getThread'] = { id: 7, agent_id: 90 };
  store.state['autonomiaBuildThreads/getStatus'] = 'ready';
  store.state['autonomiaBuildThreads/getAgent'] = AGENTE;
  store.state['autonomiaAgents/getRecords'] = [AGENTE];
  store.state['autonomiaBuildThreads/getPhase'] = 'reviewing';
};

// router.replace/push mudam a query da rota, como o vue-router faz na mesma rota.
const prepararRota = query => {
  rota.atual = reactive({ name: 'autonomia_agents_builder', query });
  const navegar = async destino => {
    if (destino.query) rota.atual.query = { ...destino.query };
  };
  router.push.mockReset();
  router.replace.mockReset();
  router.push.mockImplementation(navegar);
  router.replace.mockImplementation(navegar);
};

const montar = async ({
  query = { modelo: 'support' },
  celular = false,
  props = {},
} = {}) => {
  prepararRota(query);
  tela.celular = ref(celular);
  const wrapper = mount(AgenteCriarPage, { attachTo: document.body, props });
  await flushPromises();
  return wrapper;
};

const corpo = () => document.body;
const secaoDaConversa = wrapper =>
  wrapper
    .findAll('section')
    .find(secao => secao.find('[data-conversa]').exists());
// Troca uma ação da store sem perder o resto do mock.
const falharAcao = (nome, erro) => {
  const original = store.dispatch.getMockImplementation();
  store.dispatch.mockImplementation(async (acao, dados) => {
    if (acao === nome) {
      ordem.push(acao);
      throw erro;
    }
    return original(acao, dados);
  });
};
const conflito = () =>
  Object.assign(new Error('409'), { response: { status: 409 } });
const etapaAtual = () =>
  corpo()
    .querySelector('[aria-current="step"] [data-nome]')
    ?.textContent.trim();

describe('AgenteCriarPage', () => {
  beforeEach(() => {
    permissao.gerenciar = true;
    prepararStore();
    jornada.canaisOcupados.mockResolvedValue({ data: { payload: L2 } });
    canaisApi.get.mockReset();
    canaisApi.connect
      .mockReset()
      .mockImplementation(async (id, inbox, opcoes) => {
        ordem.push(`post:${id}:${inbox}:${opcoes?.ativar ? 'ativar' : '-'}`);
        if (opcoes?.ativar) ligadoNoServidor = true;
      });
    canaisApi.disconnect.mockReset().mockImplementation(async (id, inbox) => {
      ordem.push(`delete:${id}:${inbox}`);
    });
    alerta.mockReset();
    vi.stubGlobal('navigator', { onLine: true });
  });
  afterEach(() => {
    document.body.innerHTML = '';
    vi.unstubAllGlobals();
  });

  it('opens the Builder for the model in the query, clean and with the AI speaking first', async () => {
    const wrapper = await montar({ query: { modelo: 'sdr' } });

    expect(store.commit).toHaveBeenCalledWith('autonomiaBuildThreads/RESET');
    expect(store.commit).toHaveBeenCalledWith('autonomiaSources/SET', []);
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaBuildThreads/start', {
      type: 'sdr',
      actuation: 'external',
      with_knowledge: true,
    });
    expect(etapaAtual()).toBe('AGENTS.JORNADA.CRIAR.ETAPAS.CONTE');
    expect(wrapper.find('[data-exemplo]').exists()).toBe(true);
    // #3547 — sem botões fixos: a pergunta chega sem respostas prontas e só o campo aparece.
    expect(wrapper.find('[data-opcoes]').exists()).toBe(false);
    store.state['autonomiaBuildThreads/getMessages'] = [
      { role: 'assistant', content: 'Que tipo de negócio é o seu?' },
    ];
    store.state['autonomiaBuildThreads/getStatus'] = null;
    await flushPromises();
    expect(wrapper.find('[data-ideias]').exists()).toBe(false);
    expect(wrapper.find('[data-opcoes]').exists()).toBe(false);
    wrapper.unmount();
  });

  // #3547 — as respostas prontas são as que o Construtor escreveu para a pergunta da vez; tocar numa envia.
  it('offers the ready answers the Builder wrote for the question, and a tap sends it', async () => {
    const wrapper = await montar({ query: { modelo: 'sdr' } });
    store.state['autonomiaBuildThreads/getThread'] = { id: 7, agent_id: 90 };
    store.state['autonomiaBuildThreads/getMessages'] = [
      { role: 'assistant', content: 'Que tipo de negócio é o seu?' },
    ];
    store.state['autonomiaBuildThreads/getThreadState'] = {
      opcoes_de_resposta: ['Loja de roupas', 'Clínica de estética'],
    };
    store.state['autonomiaBuildThreads/getStatus'] = null;
    await flushPromises();

    const botoes = wrapper.findAll('[data-opcoes] button');
    expect(botoes.map(botao => botao.text())).toEqual([
      'Loja de roupas',
      'Clínica de estética',
    ]);
    await botoes[1].trigger('click');
    await flushPromises();
    expect(store.dispatch).toHaveBeenCalledWith(
      'autonomiaBuildThreads/send',
      expect.objectContaining({ content: 'Clínica de estética' })
    );
    wrapper.unmount();
  });

  it('takes the focus to the title when it replaces the "Criar agente" page (#1543)', async () => {
    const wrapper = await montar({ props: { focarTitulo: true } });
    expect(document.activeElement.tagName).toBe('H1');
    expect(document.activeElement.textContent).toContain(
      'AGENTS.JORNADA.CRIAR'
    );
    wrapper.unmount();
  });

  it('leaves the focus alone when opened straight from a link or F5', async () => {
    const wrapper = await montar();
    expect(document.activeElement.tagName).not.toBe('H1');
    wrapper.unmount();
  });

  it('points the query to the draft as soon as it exists, so F5 continues it', async () => {
    const wrapper = await montar({ query: { modelo: 'support' } });
    store.state['autonomiaBuildThreads/getThread'] = { id: 7, agent_id: 90 };
    await flushPromises();

    expect(router.replace).toHaveBeenCalledWith({ query: { agente: '90' } });
    wrapper.unmount();
  });

  it('on the computer, the phone turns into the test when the conversation closes', async () => {
    const wrapper = await montar();
    const campo = wrapper
      .get('[data-conversa]')
      .element.closest('section')
      .querySelector('textarea');
    campo.focus();
    conversaFecha();
    await flushPromises();

    expect(router.replace).toHaveBeenCalledWith({
      query: { agente: '90', etapa: 'confira' },
    });
    expect(wrapper.find('[data-confira]').exists()).toBe(true);
    expect(wrapper.find('[data-exemplo]').exists()).toBe(false);
    // A conversa continua ao lado, e o foco fica no campo (mesma tela).
    expect(wrapper.find('[data-conversa]').exists()).toBe(true);
    expect(document.activeElement).toBe(campo);
    expect(etapaAtual()).toBe('AGENTS.JORNADA.CRIAR.ETAPAS.CONFIRA');
    wrapper.unmount();
  });

  it('on the phone, closing does not switch screens: the bar offers to see the answers', async () => {
    const wrapper = await montar({ celular: true });
    expect(wrapper.find('[data-ver-exemplo]').exists()).toBe(true);
    conversaFecha();
    await flushPromises();

    expect(wrapper.find('[data-confira]').exists()).toBe(false);
    const verComo = wrapper.get('[data-ver-como]');
    expect(verComo.classes()).toContain('min-h-14');
    await verComo.trigger('click');
    await flushPromises();

    expect(router.push).toHaveBeenCalledWith({
      query: { agente: '90', etapa: 'confira' },
    });
    expect(wrapper.find('[data-confira]').exists()).toBe(true);
    expect(wrapper.find('[data-conversa]').exists()).toBe(false);
    expect(wrapper.find('[data-voltar-conversa]').exists()).toBe(true);
    wrapper.unmount();
  });

  // Jornada inteira (folha, começar, Pronto): mais passos que os outros casos. #1504 — sem teste.
  it('starts answering without any test answer, then activates and connects, and shows Pronto', async () => {
    const wrapper = await montar();
    conversaFecha();
    await flushPromises();

    const comecar = wrapper.get('[data-comecar] button');
    expect(comecar.text()).toBe('AGENTS.JORNADA.CRIAR.CONFIRA.COMECAR_NO');
    await comecar.trigger('click');
    await flushPromises();

    expect(rota.atual.query.etapa).toBe('comece');
    corpo().querySelector('[role="dialog"] [data-comecar]').click();
    await flushPromises();

    const daCriacao = passo =>
      !passo.startsWith('autonomiaBuildThreads') &&
      !passo.startsWith('autonomiaSources');
    expect(ordem.filter(daCriacao)).toEqual([
      // #1504: sem teste obrigatório. #1366: ligar é o próprio POST do canal (ativar), e o agente é relido.
      'post:90:10:ativar',
      'autonomiaAgents/show',
    ]);
    expect(rota.atual.query.etapa).toBe('pronto');
    expect(wrapper.get('h1').text()).toBe('AGENTS.JORNADA.CRIAR.PRONTO.TITULO');
    expect(document.activeElement.id).toBe('pronto-titulo');
    wrapper.unmount();
  }, 15000);

  // O teste continua funcionando: a resposta vista vai junto para o Pronto.
  it('still tests before starting, and the answer seen shows in Pronto', async () => {
    const wrapper = await montar();
    conversaFecha();
    await flushPromises();
    expect(wrapper.find('[data-teste-opcional]').exists()).toBe(true);

    await wrapper.get('[data-perguntas] button').trigger('click');
    await flushPromises();
    expect(ordem).toContain('autonomiaAgents/test');
    expect(wrapper.get('[data-confira]').text()).toContain(
      'Abrimos sim, das 9h às 13h.'
    );
    expect(wrapper.find('[data-teste-opcional]').exists()).toBe(false);

    await wrapper.get('[data-comecar] button').trigger('click');
    await flushPromises();
    corpo().querySelector('[role="dialog"] [data-comecar]').click();
    await flushPromises();
    expect(wrapper.get('[data-celular]').text()).toContain(
      'Abrimos sim, das 9h às 13h.'
    );
    wrapper.unmount();
  }, 15000);

  it('keeps the drawer open with "nothing changed" when starting fails, and reloads the inboxes', async () => {
    canaisApi.connect.mockRejectedValue(
      Object.assign(new Error('500'), { response: { status: 500 } })
    );
    const wrapper = await montar({ query: { agente: '90', etapa: 'confira' } });
    await wrapper.get('[data-comecar] button').trigger('click');
    await flushPromises();
    jornada.canaisOcupados.mockClear();
    corpo().querySelector('[role="dialog"] [data-comecar]').click();
    await flushPromises();

    expect(rota.atual.query.etapa).toBe('comece');
    expect(corpo().querySelector('[data-erro-comecar]').textContent).toContain(
      'AGENTS.JORNADA.ERRO.COMECAR_ATENDER_GARANTIA'
    );
    expect(jornada.canaisOcupados).toHaveBeenCalledTimes(1);
    // #1366: nada foi ligado (ligar é o próprio POST que falhou), então não há o que desfazer.
    expect(store.dispatch).not.toHaveBeenCalledWith(
      'autonomiaAgents/update',
      expect.anything()
    );
    wrapper.unmount();
  });

  describe('ready-made tools chosen by the Builder (#2858 F3)', () => {
    const ligarConstrutor = () => {
      store.state['accounts/getAccount'] = () => ({
        id: 1,
        name: 'Loja da Ana',
        features: {
          agente_ferramentas_prontas: true,
          agente_ferramentas_prontas_vitrine: true,
          agente_ferramentas_prontas_construtor: true,
        },
      });
    };
    const abrirRascunho = async () => {
      prepararStore({
        agente: {
          ...AGENTE,
          config: { ferramentas_sugeridas: ['fipe', 'cep'] },
        },
      });
      ligarConstrutor();
      return montar({ query: { agente: '90' } });
    };

    beforeEach(() => {
      vitrine.carregar.mockReset().mockResolvedValue();
      vitrine.incluir.mockReset().mockResolvedValue({});
      prontasApi.dispensar.mockReset().mockResolvedValue({});
    });
    afterEach(() => {
      permissao.gerenciar = true;
    });

    it('Confira shows them with "Remove", and Começar includes what stayed', async () => {
      const wrapper = await abrirRascunho();

      expect(wrapper.findAll('[data-ja-vem-item]')).toHaveLength(2);
      await wrapper
        .get('[data-ja-vem-item="fipe"] [data-ja-vem-tirar]')
        .trigger('click');
      await wrapper.get('[data-comecar] button').trigger('click');
      await flushPromises();

      expect(vitrine.incluir).toHaveBeenCalledTimes(1);
      expect(vitrine.incluir).toHaveBeenCalledWith(
        expect.objectContaining({ fonte: 'cep', agenteId: 90 })
      );
      expect(prontasApi.dispensar).toHaveBeenCalledWith(90, 'fipe');
      expect(rota.atual.query.etapa).toBe('comece');
      wrapper.unmount();
    });

    it('a failed include is told and the start goes on', async () => {
      vitrine.incluir.mockRejectedValue(new Error('GERAL'));
      const wrapper = await abrirRascunho();

      await wrapper.get('[data-comecar] button').trigger('click');
      await flushPromises();

      expect(alerta).toHaveBeenCalledWith('AGENTS.VITRINE.JA_VEM.FALHOU');
      expect(rota.atual.query.etapa).toBe('comece');
      wrapper.unmount();
    });

    it('without the tools key: a plain sentence, and the agent starts without them', async () => {
      permissao.gerenciar = false;
      const wrapper = await abrirRascunho();

      expect(wrapper.find('[data-ja-vem]').text()).toContain(
        'AGENTS.VITRINE.JA_VEM.SEM_PERMISSAO'
      );
      expect(wrapper.find('[data-ja-vem-tirar]').exists()).toBe(false);
      wrapper.unmount();
    });
  });

  it('continues a draft with instruction straight in Confira, without opening a thread', async () => {
    const wrapper = await montar({ query: { agente: '90' } });

    expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/show', 90);
    expect(ordem).not.toContain('autonomiaBuildThreads/start');
    expect(wrapper.find('[data-confira]').exists()).toBe(true);
    expect(wrapper.text()).toContain('AGENTS.JORNADA.CRIAR.CONTE.CONTINUAR');
    wrapper.unmount();
  });

  // O registro na store pode estar velho (has_instruction false) enquanto o Construtor escreve: a
  // criação não decide por ele; pergunta e quem diz "ainda não sabe o suficiente" é o 422.
  it('asks the test even with a stale draft record, and shows "not enough yet" on a 422', async () => {
    prepararStore({
      agente: { ...AGENTE, has_instruction: false },
      teste: Object.assign(new Error('422'), { response: { status: 422 } }),
    });
    const wrapper = await montar({ query: { modelo: 'support' } });
    conversaFecha();
    store.state['autonomiaAgents/getRecords'] = [
      { ...AGENTE, has_instruction: false },
    ];
    await flushPromises();
    await wrapper.get('[data-perguntas] button').trigger('click');
    await flushPromises();

    expect(ordem).toContain('autonomiaAgents/test');
    expect(wrapper.get('[data-erro-teste]').text()).toContain(
      'AGENTS.JORNADA.CRIAR.CONFIRA.INCOMPLETO'
    );
    wrapper.unmount();
  });

  // #1504 — a etapa Comece não exige mais uma resposta vista no teste.
  it('F5 on Comece without a test answer stays in Comece', async () => {
    const wrapper = await montar({ query: { agente: '90', etapa: 'comece' } });
    expect(
      corpo().querySelector('[role="dialog"] [data-comecar]')
    ).not.toBeNull();
    expect(etapaAtual()).toBe('AGENTS.JORNADA.CRIAR.ETAPAS.COMECE');
    wrapper.unmount();
  });

  it('F5 on Comece with no inbox at all falls back to Confira', async () => {
    jornada.canaisOcupados.mockResolvedValue({ data: { payload: [] } });
    const wrapper = await montar({ query: { agente: '90', etapa: 'comece' } });
    expect(corpo().querySelector('[role="dialog"]')).toBeNull();
    expect(wrapper.find('[data-confira]').exists()).toBe(true);
    wrapper.unmount();
  });

  it('F5 on Comece while the conversation is still open stays in Conte', async () => {
    const wrapper = await montar({
      query: { modelo: 'support', etapa: 'comece' },
    });
    expect(corpo().querySelector('[role="dialog"]')).toBeNull();
    expect(wrapper.find('[data-confira]').exists()).toBe(false);
    expect(etapaAtual()).toBe('AGENTS.JORNADA.CRIAR.ETAPAS.CONTE');
    wrapper.unmount();
  });

  it('sends an agent that already answers to its own page', async () => {
    prepararStore({ agente: { ...AGENTE, status: 'active', enabled: true } });
    const wrapper = await montar({ query: { agente: '90' } });
    expect(router.replace).toHaveBeenCalledWith({
      name: 'autonomia_agent_panel',
      params: { agentId: 90 },
    });
    wrapper.unmount();
  });

  // #4066 — "Responder sobre o seguro do cliente": nasce desligada; ligada, o teste usa um seguro de exemplo e o Pronto
  // mostra o passo que falta.
  describe('the customer insurance option', () => {
    const NS = 'AGENTS.JORNADA.SEGURO_DO_CLIENTE';
    const SEGURO = {
      ligado: false,
      tem_seguros: false,
      canais: [{ id: 10, nome: 'WhatsApp da Loja' }],
      atende_em: [],
    };
    // O servidor devolve o agente com o estado novo depois do PATCH.
    const servidorGrava = () => {
      const original = store.dispatch.getMockImplementation();
      store.dispatch.mockImplementation(async (acao, dados) => {
        const resposta = await original(acao, dados);
        const ligado = dados?.config?.responde_sobre_o_seguro;
        if (acao === 'autonomiaAgents/update' && ligado !== undefined) {
          store.state['autonomiaAgents/getRecords'] = store.state[
            'autonomiaAgents/getRecords'
          ].map(item => ({
            ...item,
            seguro_do_cliente: { ...item.seguro_do_cliente, ligado },
          }));
        }
        return resposta;
      });
    };
    const abrir = async seguro => {
      prepararStore({
        agente: { ...AGENTE, seguro_do_cliente: { ...SEGURO, ...seguro } },
      });
      servidorGrava();
      return montar({ query: { agente: '90', etapa: 'confira' } });
    };

    it('does not show on accounts without it', async () => {
      const wrapper = await montar({
        query: { agente: '90', etapa: 'confira' },
      });
      expect(wrapper.find('[data-opcao-seguro]').exists()).toBe(false);
      wrapper.unmount();
    });

    it('turns on, restarts the test and offers the question that shows it, once', async () => {
      const wrapper = await abrir();
      const perguntas = () =>
        wrapper.findAll('[data-perguntas] button').map(b => b.text());
      expect(perguntas()).not.toContain(`${NS}.PERGUNTA`);
      await wrapper.get('[data-perguntas] button').trigger('click');
      await flushPromises();
      expect(wrapper.get('[data-confira]').text()).not.toContain(
        `${NS}.EXEMPLO`
      );

      await wrapper.get('[data-opcao-seguro] [role="switch"]').trigger('click');
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
        id: 90,
        config: { responde_sobre_o_seguro: true },
      });
      expect(wrapper.find('[data-atualizado]').exists()).toBe(true);
      expect(perguntas()).toEqual([`${NS}.PERGUNTA`]);

      await wrapper.get('[data-perguntas] button').trigger('click');
      await flushPromises();
      expect(wrapper.get('[data-aviso]').text()).toBe(`${NS}.EXEMPLO`);
      expect(wrapper.find('[data-perguntas]').exists()).toBe(false);
      wrapper.unmount();
    });

    it('shows the missing step on Pronto', async () => {
      const wrapper = await abrir({ ligado: true });
      await wrapper.get('[data-comecar] button').trigger('click');
      await flushPromises();
      corpo().querySelector('[role="dialog"] [data-comecar]').click();
      await flushPromises();
      expect(wrapper.get('h1').text()).toBe(
        'AGENTS.JORNADA.CRIAR.PRONTO.TITULO'
      );
      await wrapper
        .get('[data-falta-um-passo] [data-resolver]')
        .trigger('click');
      expect(router.push).toHaveBeenLastCalledWith({
        name: 'relacionamentos_trazer',
      });
      wrapper.unmount();
    }, 15000);

    // #4229 — um convite por vez: quem recebe se resolve ali, e só depois vem o passo do seguro.
    describe('quem recebe, no Pronto', () => {
      const pronto = async passagem => {
        prepararStore({
          agente: {
            ...AGENTE,
            status: 'active',
            enabled: true,
            seguro_do_cliente: { ...SEGURO, ligado: true },
          },
        });
        passagemApi.ler.mockResolvedValue({ data: passagem });
        return montar({ query: { agente: '90', etapa: 'pronto' } });
      };
      const PASSAGEM = {
        pode_escolher: true,
        equipe: true,
        quem: null,
        pessoas: [
          { id: 4, name: 'Rita Lopes' },
          { id: 5, name: 'Ana Souza' },
        ],
        tambem: [],
      };

      it('asks first who receives, then shows the insurance step', async () => {
        const wrapper = await pronto({ ...PASSAGEM, passa: false });
        expect(wrapper.find('[data-que-faz]').exists()).toBe(false);
        expect(wrapper.find('[data-falta-um-passo]').exists()).toBe(false);
        await wrapper.get('[data-escolher-quem-recebe]').trigger('click');

        passagemApi.escolher.mockRejectedValueOnce(new Error('500'));
        corpo().querySelector('[role="dialog"] [data-salvar]').click();
        await flushPromises();
        const erro = corpo().querySelector('[data-erro]');
        expect(erro).not.toBeNull();
        expect(wrapper.find('[data-convite-quem-recebe]').exists()).toBe(true);

        passagemApi.escolher.mockResolvedValue({
          data: { ...PASSAGEM, passa: true },
        });
        erro.querySelector('button').click();
        await flushPromises();
        expect(passagemApi.escolher).toHaveBeenLastCalledWith(90, null);
        expect(wrapper.find('[data-que-faz]').exists()).toBe(true);
        expect(wrapper.find('[data-convite-quem-recebe]').exists()).toBe(false);
        expect(wrapper.find('[data-falta-um-passo]').exists()).toBe(true);
        wrapper.unmount();
      });

      it('shows the step the person can take when they cannot choose', async () => {
        const wrapper = await pronto({ passa: false, pode_escolher: false });
        expect(wrapper.find('[data-convite-quem-recebe]').exists()).toBe(false);
        expect(wrapper.find('[data-falta-um-passo]').exists()).toBe(true);
        wrapper.unmount();
      });
    });

    it('shows no step on Pronto when nothing is missing', async () => {
      prepararStore({
        agente: {
          ...AGENTE,
          status: 'active',
          enabled: true,
          seguro_do_cliente: {
            ...SEGURO,
            ligado: true,
            tem_seguros: true,
            atende_em: SEGURO.canais,
          },
        },
      });
      const wrapper = await montar({
        query: { agente: '90', etapa: 'pronto' },
      });
      expect(wrapper.find('[data-ver]').exists()).toBe(true);
      expect(wrapper.find('[data-falta-um-passo]').exists()).toBe(false);
      wrapper.unmount();
    });
  });

  it('F5 on Pronto shows where the agent answers, from the inbox reading', async () => {
    prepararStore({ agente: { ...AGENTE, status: 'active', enabled: true } });
    jornada.canaisOcupados.mockResolvedValue({
      data: {
        payload: [
          {
            ...L2[0],
            occupied_by: { kind: 'agent', agent_id: 90, agent_name: 'Duda' },
          },
        ],
      },
    });
    const wrapper = await montar({ query: { agente: '90', etapa: 'pronto' } });
    expect(wrapper.get('h1').text()).toBe('AGENTS.JORNADA.CRIAR.PRONTO.TITULO');
    expect(wrapper.find('[data-celular]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('shows a card with one way out when the draft cannot be opened', async () => {
    prepararStore({ falhaShow: true });
    const wrapper = await montar({ query: { agente: '90' } });
    const erro = wrapper.get('[data-erro-abrir]');
    expect(erro.text()).toContain('AGENTS.JORNADA.CRIAR.ERRO_ABRIR');
    wrapper.unmount();
  });

  it('asks before leaving a draft, and says it stays as Not finished', async () => {
    const wrapper = await montar({ query: { agente: '90' } });
    HTMLDialogElement.prototype.showModal ||= function abrir() {
      this.open = true;
    };
    HTMLDialogElement.prototype.close ||= function fechar() {
      this.open = false;
    };
    await wrapper.get('[data-voltar-lista]').trigger('click');
    expect(router.push).not.toHaveBeenCalled();
    expect(corpo().textContent).toContain('AGENTS.JORNADA.CRIAR.SAIR.FICAR');
    wrapper.unmount();
  });

  it('leaves at once when nothing was created yet', async () => {
    const wrapper = await montar();
    await wrapper.get('[data-voltar-lista]').trigger('click');
    expect(router.push).toHaveBeenCalledWith({
      name: 'autonomia_agents_index',
    });
    expect(alerta).not.toHaveBeenCalled();
    wrapper.unmount();
  });

  // #1504 — "Fazer ajustes avançados": parado (paused, não rascunho), sem caixa, e a página dele.
  it('"Make advanced adjustments" pauses the agent without any inbox and opens its page', async () => {
    const wrapper = await montar({ query: { agente: '90' } });
    await wrapper.get('[data-ajustes-botao]').trigger('click');
    await flushPromises();

    expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
      id: 90,
      enabled: false,
      status: 'paused',
    });
    expect(canaisApi.connect).not.toHaveBeenCalled();
    expect(ordem.some(passo => passo.startsWith('post:'))).toBe(false);
    expect(router.push).toHaveBeenCalledWith({
      name: 'autonomia_agent_panel',
      params: { agentId: 90 },
    });
    expect(store.state['autonomiaAgents/getRecords'][0]).toMatchObject({
      status: 'paused',
      enabled: false,
    });
    expect(alerta).not.toHaveBeenCalled();
    wrapper.unmount();
    // A conversa estava fechada: nada de fechar de novo no servidor.
    expect(ordem).not.toContain('autonomiaBuildThreads/completeMaterials');
  });

  it('works without any test answer, right after the conversation closes', async () => {
    const wrapper = await montar();
    conversaFecha();
    await flushPromises();
    await wrapper.get('[data-ajustes-botao]').trigger('click');
    await flushPromises();
    expect(ordem).not.toContain('autonomiaAgents/test');
    expect(router.push).toHaveBeenCalledWith({
      name: 'autonomia_agent_panel',
      params: { agentId: 90 },
    });
    wrapper.unmount();
  });

  it('stays in Confira and says nothing changed when pausing fails', async () => {
    const wrapper = await montar({ query: { agente: '90' } });
    falharAcao('autonomiaAgents/update', new Error('500'));
    await wrapper.get('[data-ajustes-botao]').trigger('click');
    await flushPromises();

    expect(alerta).toHaveBeenCalledWith(
      'AGENTS.JORNADA.CRIAR.CONFIRA.AJUSTES_ERRO'
    );
    expect(router.push).not.toHaveBeenCalled();
    expect(wrapper.find('[data-confira]').exists()).toBe(true);
    expect(
      wrapper.get('[data-ajustes-botao]').attributes('aria-busy')
    ).toBeUndefined();
    wrapper.unmount();
  });

  it('says nothing changed when the agent is missing, instead of doing nothing', async () => {
    const wrapper = await montar({ query: { agente: '90' } });
    store.state['autonomiaAgents/getRecords'] = [];
    await flushPromises();
    await wrapper.get('[data-ajustes-botao]').trigger('click');
    await flushPromises();
    expect(alerta).toHaveBeenCalledWith(
      'AGENTS.JORNADA.CRIAR.CONFIRA.AJUSTES_ERRO'
    );
    expect(
      store.dispatch.mock.calls.some(
        ([acao]) => acao === 'autonomiaAgents/update'
      )
    ).toBe(false);
    expect(router.push).not.toHaveBeenCalled();
    wrapper.unmount();
  });

  it('keeps Começar busy while the inboxes load, and starts once they arrive', async () => {
    let responder;
    jornada.canaisOcupados.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          responder = resolve;
        })
    );
    const wrapper = await montar({ query: { agente: '90' } });
    const botao = () => wrapper.get('[data-comecar] button');
    expect(botao().attributes('aria-busy')).toBe('true');
    await botao().trigger('click');
    await flushPromises();
    expect(rota.atual.query.etapa).not.toBe('comece');

    responder({ data: { payload: L2 } });
    await flushPromises();
    expect(botao().attributes('aria-busy')).toBeUndefined();
    await botao().trigger('click');
    await flushPromises();
    expect(rota.atual.query.etapa).toBe('comece');
    wrapper.unmount();
  });

  it('"Back to Agents" at the top still keeps the draft as Not finished', async () => {
    HTMLDialogElement.prototype.showModal ||= function abrir() {
      this.open = true;
    };
    HTMLDialogElement.prototype.close ||= function fechar() {
      this.open = false;
    };
    const wrapper = await montar({ query: { agente: '90' } });
    await wrapper.get('[data-voltar-lista]').trigger('click');
    const sair = [...corpo().querySelectorAll('[data-botoes] button')].find(
      botao => botao.textContent.includes('AGENTS.JORNADA.CRIAR.SAIR.SAIR')
    );
    sair.click();
    await flushPromises();
    expect(router.push).toHaveBeenCalledWith({
      name: 'autonomia_agents_index',
    });
    expect(alerta).toHaveBeenCalledWith('AGENTS.JORNADA.CRIAR.SAIR.FEITO');
    expect(
      store.dispatch.mock.calls.some(
        ([acao]) => acao === 'autonomiaAgents/update'
      )
    ).toBe(false);
    wrapper.unmount();
  });

  // Com contexto: a pergunta e a resposta vão para o campo da conversa, e a pessoa completa o porquê.
  it('"Wrong answer?" fills the conversation field with the question and the answer (and opens it on the phone)', async () => {
    const wrapper = await montar({
      query: { agente: '90', etapa: 'confira' },
      celular: true,
    });
    await wrapper.get('[data-perguntas] button').trigger('click');
    await flushPromises();
    await wrapper.get('[data-respondeu-errado]').trigger('click');
    await flushPromises();

    expect(ordem).not.toContain('autonomiaBuildThreads/start');
    expect(rota.atual.query.etapa).toBe('conte');
    expect(secaoDaConversa(wrapper).get('textarea').element.value).toBe(
      'AGENTS.JORNADA.CRIAR.CONFIRA.RESPONDEU_ERRADO_RASCUNHO'
    );
    wrapper.unmount();
  });

  it('gives the typed text back to the field when the Builder is still busy (409)', async () => {
    const wrapper = await montar();
    store.state['autonomiaBuildThreads/getStatus'] = 'open';
    await flushPromises();
    falharAcao('autonomiaBuildThreads/send', conflito());
    const secao = secaoDaConversa(wrapper);
    await secao.get('textarea').setValue('Loja de roupas');
    await secao.get('form').trigger('submit');
    await flushPromises();

    expect(ordem).toContain('autonomiaBuildThreads/send');
    expect(secao.get('textarea').element.value).toBe('Loja de roupas');
    expect(secao.get('[data-espere]').exists()).toBe(true);
    wrapper.unmount();
  });

  it('F5 on a draft keeps the model: the test questions come from the agent type', async () => {
    prepararStore({ agente: { ...AGENTE, agent_type: 'sdr' } });
    const wrapper = await montar({ query: { agente: '90' } });
    const perguntas = wrapper.get('[data-perguntas]').findAll('button');
    expect(perguntas[0].text()).toBe(
      'AGENTS.JORNADA.CRIAR.CONFIRA.PERGUNTAS.PEDIDO'
    );
    wrapper.unmount();
  });

  it('says in one sentence that nothing changed when an internal agent cannot start', async () => {
    prepararStore({ agente: { ...AGENTE, actuation: 'internal' } });
    const wrapper = await montar({ query: { agente: '90' } });
    await wrapper.get('[data-perguntas] button').trigger('click');
    await flushPromises();
    falharAcao('autonomiaAgents/update', new Error('500'));
    await wrapper.get('[data-comecar] button').trigger('click');
    await flushPromises();

    expect(alerta).toHaveBeenCalledWith(
      'AGENTS.JORNADA.CRIAR.COMECE.ERRO_INTERNO'
    );
    wrapper.unmount();
  });

  it('reads the inboxes again when Comece opens and when the window gets focus back', async () => {
    const wrapper = await montar({ query: { agente: '90' } });
    await wrapper.get('[data-perguntas] button').trigger('click');
    await flushPromises();
    jornada.canaisOcupados.mockClear();
    await wrapper.get('[data-comecar] button').trigger('click');
    await flushPromises();
    expect(jornada.canaisOcupados).toHaveBeenCalledTimes(1);

    window.dispatchEvent(new Event('focus'));
    await flushPromises();
    expect(jornada.canaisOcupados).toHaveBeenCalledTimes(2);
    wrapper.unmount();
  });

  // #1427 — na Fase 2 o servidor confere a foto do teste: a recusada mostra o motivo, sai do celular e devolve o texto.
  it('shows why the server refused the photo of the test and gives the written text back', async () => {
    const recusa = Object.assign(new Error('422'), {
      response: {
        status: 422,
        data: {
          code: 'foto_recusada',
          error: 'Mande uma foto parada. Foto animada não dá para ler.',
        },
      },
    });
    prepararStore({ teste: recusa });
    const { createObjectURL, revokeObjectURL } = URL;
    URL.createObjectURL = () => 'blob:x';
    URL.revokeObjectURL = () => {};
    const wrapper = await montar({ query: { agente: '90' } });
    const confira = wrapper.get('[data-confira]');
    const seletor = confira.get('input[type="file"]');
    Object.defineProperty(seletor.element, 'files', {
      value: [new File(['x'], 'animada.gif', { type: 'image/gif' })],
    });
    await seletor.trigger('change');
    await confira.get('textarea').setValue('Quanto custa este?');
    await confira.get('form').trigger('submit');

    await vi.waitFor(() =>
      expect(wrapper.find('[data-erro-teste]').exists()).toBe(true)
    );
    await flushPromises();
    const erro = wrapper.get('[data-erro-teste]');
    expect(erro.text()).toContain(
      'Mande uma foto parada. Foto animada não dá para ler.'
    );
    expect(erro.find('button').exists()).toBe(false);
    expect(wrapper.find('[data-balao="cliente"]').exists()).toBe(false);
    expect(wrapper.get('[data-confira] textarea').element.value).toBe(
      'Quanto custa este?'
    );
    wrapper.unmount();
    URL.createObjectURL = createObjectURL;
    URL.revokeObjectURL = revokeObjectURL;
  });

  it('a photo without text in the test goes with a default text and shows in the customer bubble', async () => {
    // O jsdom não tem prévia de arquivo; o campo pede uma para mostrar a foto antes de mandar.
    const { createObjectURL, revokeObjectURL } = URL;
    URL.createObjectURL = () => 'blob:x';
    URL.revokeObjectURL = () => {};
    const wrapper = await montar({ query: { agente: '90' } });
    const confira = wrapper.get('[data-confira]');
    const seletor = confira.get('input[type="file"]');
    Object.defineProperty(seletor.element, 'files', {
      value: [new File(['x'], 'vitrine.png', { type: 'image/png' })],
    });
    await seletor.trigger('change');
    await confira.get('form').trigger('submit');

    await vi.waitFor(() =>
      expect(store.dispatch).toHaveBeenCalledWith(
        'autonomiaAgents/test',
        expect.objectContaining({
          message: 'AGENTS.JORNADA.CRIAR.CONFIRA.FOTO',
          images: [expect.stringContaining('data:image/png')],
        })
      )
    );
    await flushPromises();
    expect(wrapper.find('[data-balao="cliente"] img').exists()).toBe(true);
    wrapper.unmount();
    URL.createObjectURL = createObjectURL;
    URL.revokeObjectURL = revokeObjectURL;
  });

  it('clears the test and says "Updated" when the Builder changes the agent again', async () => {
    const wrapper = await montar();
    conversaFecha();
    await flushPromises();
    await wrapper.get('[data-perguntas] button').trigger('click');
    await flushPromises();

    store.state['autonomiaBuildThreads/getPhase'] = 'interviewing';
    await nextTick();
    store.state['autonomiaBuildThreads/getPhase'] = 'reviewing';
    await flushPromises();

    expect(wrapper.find('[data-atualizado]').exists()).toBe(true);
    expect(wrapper.findAll('[data-balao]')).toHaveLength(0);
    wrapper.unmount();
  });

  it('without the inbox reading, offers the free inboxes of the agent', async () => {
    jornada.canaisOcupados.mockRejectedValue(new Error('404'));
    canaisApi.get.mockResolvedValue({
      data: {
        payload: [],
        eligible_inboxes: [
          { id: 12, name: 'Chat do site', channel_type: 'Channel::WebWidget' },
        ],
      },
    });
    const wrapper = await montar({ query: { agente: '90' } });
    await flushPromises();
    await wrapper.get('[data-perguntas] button').trigger('click');
    await flushPromises();

    expect(canaisApi.get).toHaveBeenCalledWith(90);
    expect(wrapper.get('[data-comecar] button').text()).toBe(
      'AGENTS.JORNADA.CRIAR.CONFIRA.COMECAR_NO'
    );
    await wrapper.get('[data-comecar] button').trigger('click');
    await flushPromises();
    expect(corpo().textContent).toContain(
      'AGENTS.JORNADA.ONDE_QUANDO.SEM_LEITURA'
    );
    wrapper.unmount();
  });

  // #2489 (5b): o dono pediu Instagram e a conta tem também um WhatsApp livre; sem certeza, a pessoa escolhe.
  it('with more than one free inbox, the button says "choose channel" and Comece opens with none marked', async () => {
    jornada.canaisOcupados.mockResolvedValue({
      data: {
        payload: [
          ...L2,
          {
            inbox_id: 15,
            name: 'Instagram da Loja',
            channel_type: 'Channel::Instagram',
            occupied_by: null,
          },
        ],
      },
    });
    const wrapper = await montar({ query: { agente: '90' } });
    await wrapper.get('[data-perguntas] button').trigger('click');
    await flushPromises();

    expect(wrapper.get('[data-comecar] button').text()).toBe(
      'AGENTS.JORNADA.CRIAR.CONFIRA.ESCOLHER_CANAL'
    );
    expect(wrapper.find('[data-sem-canal]').exists()).toBe(false);
    await wrapper.get('[data-comecar] button').trigger('click');
    await flushPromises();

    const comece = wrapper.findComponent({ name: 'EtapaComece' });
    expect(comece.exists()).toBe(true);
    expect(comece.props('ondeInicial')).toBeNull();
    expect(canaisApi.connect).not.toHaveBeenCalled();
    wrapper.unmount();
  });

  it('with only a busy inbox, the button says "choose channel" and nothing is marked', async () => {
    jornada.canaisOcupados.mockResolvedValue({ data: { payload: [L2[1]] } });
    const wrapper = await montar({ query: { agente: '90' } });
    await wrapper.get('[data-perguntas] button').trigger('click');
    await flushPromises();

    expect(wrapper.get('[data-comecar] button').text()).toBe(
      'AGENTS.JORNADA.CRIAR.CONFIRA.ESCOLHER_CANAL'
    );
    await wrapper.get('[data-comecar] button').trigger('click');
    await flushPromises();
    expect(
      wrapper.findComponent({ name: 'EtapaComece' }).props('ondeInicial')
    ).toBeNull();
    wrapper.unmount();
  });

  // Achado do tester (#2489): uma livre e uma ocupada, as duas fora do alcance, abriam um Comece todo bloqueado.
  it('with every inbox out of reach (one free, one busy), shows the notice and no empty button', async () => {
    jornada.canaisOcupados.mockResolvedValue({
      data: {
        payload: [
          { ...L2[0], alcanca: false },
          { ...L2[1], alcanca: false },
        ],
      },
    });
    const wrapper = await montar({ query: { agente: '90' } });
    await wrapper.get('[data-perguntas] button').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-comecar]').exists()).toBe(false);
    expect(wrapper.find('[data-sem-canal]').exists()).toBe(true);
    wrapper.unmount();
  });

  it('with no inbox at all, the button becomes "connect a channel"', async () => {
    jornada.canaisOcupados.mockResolvedValue({ data: { payload: [] } });
    const wrapper = await montar({ query: { agente: '90' } });
    await wrapper.get('[data-perguntas] button').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-comecar]').exists()).toBe(false);
    expect(wrapper.get('[data-conectar]').attributes('href')).toBe(
      '/app/settings_inbox_new'
    );
    wrapper.unmount();
  });

  it('an internal agent starts answering without choosing an inbox (and without a test)', async () => {
    prepararStore({ agente: { ...AGENTE, actuation: 'internal' } });
    const wrapper = await montar({ query: { agente: '90' } });
    await wrapper.get('[data-comecar] button').trigger('click');
    await flushPromises();

    expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
      id: 90,
      enabled: true,
      status: 'active',
    });
    expect(canaisApi.connect).not.toHaveBeenCalled();
    expect(wrapper.get('h1').text()).toBe(
      'AGENTS.JORNADA.CRIAR.PRONTO.TITULO_COPILOTO'
    );
    expect(wrapper.text()).toContain(
      'AGENTS.JORNADA.CRIAR.PRONTO.EQUIPE_COPILOTO'
    );
    wrapper.unmount();
  });

  describe('Copiloto da equipe (#1494)', () => {
    const INTERNO = { ...AGENTE, actuation: 'internal' };

    it('opens the Builder as internal, without the customer example nor the store ideas', async () => {
      const wrapper = await montar({ query: { atuacao: 'interno' } });

      expect(store.dispatch).toHaveBeenCalledWith(
        'autonomiaBuildThreads/start',
        { type: 'custom', actuation: 'internal', with_knowledge: true }
      );
      const exemplo = wrapper.get('[data-exemplo]');
      expect(exemplo.text()).toContain(
        'AGENTS.JORNADA.CRIAR.EXEMPLO.TITULO_COPILOTO'
      );
      expect(exemplo.find('[data-exemplo-copiloto]').exists()).toBe(true);
      expect(exemplo.text()).not.toContain('AGENTS.JORNADA.MODELOS.EXEMPLO');
      expect(exemplo.text()).not.toContain('.CLIENTE');

      store.state['autonomiaBuildThreads/getMessages'] = [
        { role: 'assistant', content: 'Como a equipe vai usar você?' },
      ];
      store.state['autonomiaBuildThreads/getStatus'] = null;
      await flushPromises();
      expect(wrapper.find('[data-ideias]').exists()).toBe(false);
      expect(
        secaoDaConversa(wrapper).get('textarea').attributes('placeholder')
      ).toBe('AGENTS.JORNADA.CRIAR.CONTE.EXEMPLO_COPILOTO');
      wrapper.unmount();
    });

    it('points the query to the draft without ?atuacao=, and F5 continues the same copilot', async () => {
      const wrapper = await montar({ query: { atuacao: 'interno' } });
      store.state['autonomiaBuildThreads/getThread'] = { id: 7, agent_id: 90 };
      await flushPromises();
      expect(router.replace).toHaveBeenCalledWith({ query: { agente: '90' } });
      // Rascunho já existe, o registro ainda não chegou: continua copiloto.
      expect(wrapper.find('[data-exemplo-copiloto]').exists()).toBe(true);
      wrapper.unmount();

      prepararStore({ agente: INTERNO });
      const depoisDoF5 = await montar({ query: { agente: '90' } });
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/show', 90);
      expect(
        store.dispatch.mock.calls.some(
          ([acao]) => acao === 'autonomiaBuildThreads/start'
        )
      ).toBe(false);
      expect(depoisDoF5.get('[data-confira]').text()).toContain(
        'AGENTS.JORNADA.CRIAR.CONFIRA.TITULO_COPILOTO'
      );
      depoisDoF5.unmount();
    });

    it('tests with team questions and starts helping the team without a channel', async () => {
      prepararStore({ agente: INTERNO });
      const wrapper = await montar({ query: { agente: '90' } });
      const perguntas = wrapper
        .findAll('[data-perguntas] button')
        .map(botao => botao.text());
      expect(perguntas).toEqual([
        'AGENTS.JORNADA.CRIAR.CONFIRA.PERGUNTAS.COMO_RESPONDO',
        'AGENTS.JORNADA.CRIAR.CONFIRA.PERGUNTAS.PROXIMO_PASSO',
        'AGENTS.JORNADA.CRIAR.CONFIRA.PERGUNTAS.RASCUNHO',
      ]);

      await wrapper.get('[data-perguntas] button').trigger('click');
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith(
        'autonomiaAgents/test',
        expect.objectContaining({
          agentId: 90,
          message: 'AGENTS.JORNADA.CRIAR.CONFIRA.PERGUNTAS.COMO_RESPONDO',
        })
      );
      const comecar = wrapper.get('[data-comecar]');
      expect(comecar.text()).toContain(
        'AGENTS.JORNADA.CRIAR.CONFIRA.COMECAR_COPILOTO'
      );
      expect(comecar.text()).toContain(
        'AGENTS.JORNADA.CRIAR.CONFIRA.COMECAR_TEXTO_COPILOTO'
      );
      expect(wrapper.find('[data-sem-canal]').exists()).toBe(false);

      await comecar.get('button').trigger('click');
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
        id: 90,
        enabled: true,
        status: 'active',
      });
      expect(canaisApi.connect).not.toHaveBeenCalled();
      expect(corpo().querySelector('[role="dialog"]')).toBeNull();
      expect(wrapper.get('h1').text()).toBe(
        'AGENTS.JORNADA.CRIAR.PRONTO.TITULO_COPILOTO'
      );
      wrapper.unmount();
    });

    it('says nothing changed and stays in Confira when the copilot cannot start', async () => {
      prepararStore({ agente: INTERNO });
      const wrapper = await montar({ query: { agente: '90' } });
      await wrapper.get('[data-perguntas] button').trigger('click');
      await flushPromises();
      falharAcao('autonomiaAgents/update', new Error('500'));
      await wrapper.get('[data-comecar] button').trigger('click');
      await flushPromises();

      expect(alerta).toHaveBeenCalledTimes(1);
      expect(alerta).toHaveBeenCalledWith(
        'AGENTS.JORNADA.CRIAR.COMECE.ERRO_INTERNO'
      );
      expect(wrapper.find('[data-confira]').exists()).toBe(true);
      expect(wrapper.get('h1').text()).toBe('AGENTS.JORNADA.CRIAR.TITULO');
      expect(etapaAtual()).toBe('AGENTS.JORNADA.CRIAR.ETAPAS.CONFIRA');
      wrapper.unmount();
    });

    it('"Make advanced adjustments" pauses the copilot and opens its page, with no inbox', async () => {
      prepararStore({ agente: INTERNO });
      const wrapper = await montar({ query: { agente: '90' } });
      expect(wrapper.find('[data-teste-opcional]').exists()).toBe(true);
      await wrapper.get('[data-ajustes-botao]').trigger('click');
      await flushPromises();

      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
        id: 90,
        enabled: false,
        status: 'paused',
      });
      expect(canaisApi.connect).not.toHaveBeenCalled();
      expect(router.push).toHaveBeenCalledWith({
        name: 'autonomia_agent_panel',
        params: { agentId: 90 },
      });
      wrapper.unmount();
    });

    it('on the phone, the Confira title is the team one', async () => {
      prepararStore({ agente: INTERNO });
      const wrapper = await montar({
        query: { agente: '90', etapa: 'confira' },
        celular: true,
      });
      expect(wrapper.get('h1').text()).toBe(
        'AGENTS.JORNADA.CRIAR.CONFIRA.TITULO_COPILOTO'
      );
      wrapper.unmount();

      prepararStore();
      const externo = await montar({
        query: { agente: '90', etapa: 'confira' },
        celular: true,
      });
      expect(externo.get('h1').text()).toBe(
        'AGENTS.JORNADA.CRIAR.CONFIRA.TITULO'
      );
      externo.unmount();
    });

    it('the team question shows as a team bubble, never as a customer one', async () => {
      prepararStore({ agente: INTERNO });
      const wrapper = await montar({ query: { agente: '90' } });
      await wrapper.get('[data-perguntas] button').trigger('click');
      await flushPromises();
      const confira = wrapper.get('[data-confira]');
      expect(confira.find('[data-balao="equipe"]').exists()).toBe(true);
      expect(confira.find('[data-balao="cliente"]').exists()).toBe(false);
      wrapper.unmount();
    });

    it('never reads the inboxes for a copilot, on mount nor on focus', async () => {
      prepararStore({ agente: INTERNO });
      jornada.canaisOcupados.mockClear();
      const rascunho = await montar({ query: { agente: '90' } });
      window.dispatchEvent(new Event('focus'));
      await flushPromises();
      expect(jornada.canaisOcupados).not.toHaveBeenCalled();
      rascunho.unmount();

      prepararStore();
      const novo = await montar({ query: { atuacao: 'interno' } });
      expect(jornada.canaisOcupados).not.toHaveBeenCalled();
      novo.unmount();
    });

    it('still reads the inboxes once on mount for the customer agent', async () => {
      jornada.canaisOcupados.mockClear();
      const rascunho = await montar({ query: { agente: '90' } });
      expect(jornada.canaisOcupados).toHaveBeenCalledTimes(1);
      rascunho.unmount();

      jornada.canaisOcupados.mockClear();
      const novo = await montar({ query: { modelo: 'support' } });
      expect(jornada.canaisOcupados).toHaveBeenCalledTimes(1);
      novo.unmount();
    });

    it('keeps the customer agent as it was: customer questions, example and start in a channel', async () => {
      const wrapper = await montar({ query: { agente: '90' } });
      const confira = wrapper.get('[data-confira]');
      expect(confira.text()).toContain('AGENTS.JORNADA.CRIAR.CONFIRA.TITULO');
      expect(confira.text()).not.toContain('_COPILOTO');
      expect(wrapper.get('[data-perguntas] button').text()).toBe(
        'AGENTS.JORNADA.CRIAR.CONFIRA.PERGUNTAS.QUANTO_CUSTA'
      );
      await wrapper.get('[data-perguntas] button').trigger('click');
      await flushPromises();
      expect(wrapper.get('[data-comecar]').text()).toContain(
        'AGENTS.JORNADA.CRIAR.CONFIRA.COMECAR_NO'
      );
      expect(wrapper.get('[data-comecar]').text()).toContain(
        'AGENTS.JORNADA.CRIAR.CONFIRA.COMECAR_TEXTO'
      );
      wrapper.unmount();

      const nova = await montar({ query: { modelo: 'support' } });
      expect(nova.find('[data-exemplo-copiloto]').exists()).toBe(false);
      expect(nova.get('[data-exemplo]').text()).toContain(
        'AGENTS.JORNADA.CRIAR.EXEMPLO.TITULO'
      );
      expect(nova.get('[data-exemplo]').text()).not.toContain('_COPILOTO');
      nova.unmount();
    });
  });

  it('stops the Builder polling when leaving the page', async () => {
    const wrapper = await montar();
    wrapper.unmount();
    expect(store.dispatch).toHaveBeenCalledWith(
      'autonomiaBuildThreads/stopPolling'
    );
  });

  it('never renders a native select', async () => {
    const wrapper = await montar({ query: { agente: '90' } });
    expect(corpo().querySelector('select')).toBeNull();
    wrapper.unmount();
  });

  // #3547: o rascunho nasce "Novo agente"; o Construtor grava nele o nome que o dono deu, e a conversa relê o agente.
  describe('Nome do agente durante a conversa (#3547)', () => {
    const rascunho = nome => {
      store.state['autonomiaBuildThreads/getThread'] = { id: 7, agent_id: 90 };
      store.state['autonomiaBuildThreads/getStatus'] = null;
      store.state['autonomiaAgents/getRecords'] = [{ ...AGENTE, name: nome }];
    };
    const legenda = wrapper =>
      wrapper.get('[data-exemplo] [data-legenda-exemplo]').text();

    it('with the temporary name, the page talks about "the agent", never "Novo agente"', async () => {
      // A releitura do fim do turno também devolve o provisório.
      prepararStore({ agente: { ...AGENTE, name: 'Novo agente' } });
      const wrapper = await montar();
      rascunho('Novo agente');
      await flushPromises();

      expect(legenda(wrapper)).toBe(
        'AGENTS.JORNADA.CRIAR.EXEMPLO.LEGENDA_SEM_NOME'
      );
      expect(wrapper.get('[data-exemplo] [data-base] h2').text()).toBe(
        'AGENTS.JORNADA.CRIAR.BASE.TITULO_SEM_NOME'
      );
      wrapper.unmount();
    });

    it('reads the agent again at the end of each interview turn and shows the name the owner gave', async () => {
      const wrapper = await montar();
      rascunho('Novo agente');
      store.state['autonomiaBuildThreads/getStatus'] = 'processing';
      await flushPromises();
      store.dispatch.mockClear();

      // O servidor gravou o nome no rascunho; a releitura do fim do turno o traz para a lista.
      const comNome = { ...AGENTE, name: 'Clara' };
      store.dispatch.mockImplementation(async acao => {
        if (acao !== 'autonomiaAgents/show') return null;
        store.state['autonomiaAgents/getRecords'] = [comNome];
        return comNome;
      });
      store.state['autonomiaBuildThreads/getStatus'] = 'open';
      await flushPromises();

      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/show', 90);
      expect(legenda(wrapper)).toBe('AGENTS.JORNADA.CRIAR.EXEMPLO.LEGENDA');
      const base = wrapper.findComponent(BaseDaCriacao);
      expect(base.props('nome')).toBe('Clara');
      expect(base.props('semNome')).toBe(false);
      wrapper.unmount();
    });

    it('does not read the agent again without a draft, nor on the turn that closes', async () => {
      const wrapper = await montar();
      // Turno da abertura, ainda sem rascunho (agent_id nulo).
      store.state['autonomiaBuildThreads/getThread'] = {
        id: 7,
        agent_id: null,
      };
      store.state['autonomiaBuildThreads/getStatus'] = 'processing';
      await flushPromises();
      store.dispatch.mockClear();
      store.state['autonomiaBuildThreads/getStatus'] = 'open';
      await flushPromises();
      expect(store.dispatch).not.toHaveBeenCalledWith(
        'autonomiaAgents/show',
        expect.anything()
      );

      // Turno que fecha: a fase já é `reviewing` quando o "pensando" acaba. Só a leitura do fechamento (a da
      // conversa) acontece; a página não soma uma segunda.
      rascunho('Novo agente');
      store.state['autonomiaBuildThreads/getStatus'] = 'processing';
      await flushPromises();
      store.dispatch.mockClear();
      store.state['autonomiaBuildThreads/getPhase'] = 'reviewing';
      store.state['autonomiaBuildThreads/getStatus'] = 'ready';
      await flushPromises();
      const leituras = store.dispatch.mock.calls.filter(
        ([acao]) => acao === 'autonomiaAgents/show'
      );
      expect(leituras).toEqual([['autonomiaAgents/show', 90]]);
      wrapper.unmount();
    });
  });

  // #1503 — "Base de conhecimento de {nome}" só no Conte, a mesma lista do clipe da conversa.
  describe('Base de conhecimento no Conte (#1503)', () => {
    const responder = (nome, resposta) => {
      const original = store.dispatch.getMockImplementation();
      store.dispatch.mockImplementation(async (acao, dados) => {
        if (acao === nome) {
          ordem.push(acao);
          return typeof resposta === 'function' ? resposta(dados) : resposta;
        }
        return original(acao, dados);
      });
    };
    // O rascunho existe e a IA já respondeu (não está mais pensando).
    const comRascunho = () => {
      store.state['autonomiaBuildThreads/getThread'] = { id: 7, agent_id: 90 };
      store.state['autonomiaBuildThreads/getStatus'] = null;
    };
    const escolher = async (entrada, arquivo) => {
      Object.defineProperty(entrada.element, 'files', {
        value: [arquivo],
        configurable: true,
      });
      await entrada.trigger('change');
    };
    const pdf = nome => new File(['x'], nome, { type: 'application/pdf' });
    const naConversa = wrapper =>
      wrapper
        .get('[data-conversa]')
        .findAll('[data-material]')
        .map(item => item.attributes('aria-label'));
    const naCaixa = () =>
      [...corpo().querySelectorAll('[data-base] [data-fonte]')].map(item =>
        item.textContent.trim()
      );

    beforeEach(() => {
      let proxima = 40;
      responder('autonomiaSources/create', () => {
        proxima += 1;
        return { id: proxima };
      });
    });

    it('shows the box under the example in Conte, and not in Confira', async () => {
      const wrapper = await montar();
      // Agente novo ainda sem nome: "Base de conhecimento do agente".
      const caixa = wrapper.get('[data-exemplo] [data-base]');
      expect(caixa.get('h2').text()).toBe(
        'AGENTS.JORNADA.CRIAR.BASE.TITULO_SEM_NOME'
      );
      expect(caixa.find('[data-base-vazia]').exists()).toBe(true);

      conversaFecha();
      await flushPromises();
      expect(wrapper.find('[data-confira]').exists()).toBe(true);
      expect(wrapper.find('[data-base]').exists()).toBe(false);
      wrapper.unmount();
    });

    it('a file added in the box shows in the conversation, and one from the clip shows in the box', async () => {
      const wrapper = await montar();
      comRascunho();
      await flushPromises();

      await wrapper.get('[data-base-adicionar-botao]').trigger('click');
      await escolher(wrapper.get('[data-base-seletor]'), pdf('Cardápio.pdf'));
      await flushPromises();
      expect(naConversa(wrapper)).toEqual(['Cardápio']);
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/create', {
        agentId: 90,
        descriptor: { file: expect.any(File), kind: 'knowledge' },
      });

      const secao = secaoDaConversa(wrapper);
      await escolher(secao.get('input[type="file"]'), pdf('Tabela.pdf'));
      await secao.get('form').trigger('submit');
      await flushPromises();
      expect(naConversa(wrapper)).toEqual(['Cardápio', 'Tabela']);
      expect(naCaixa().join('|')).toContain('Cardápio.pdf');
      expect(naCaixa().join('|')).toContain('Tabela.pdf');
      wrapper.unmount();
    });

    it('a website added in the box shows in the conversation with the globe', async () => {
      const wrapper = await montar();
      comRascunho();
      await flushPromises();
      await wrapper.get('[data-base-adicionar-botao]').trigger('click');
      await wrapper.get('[data-base-site]').setValue('loja.com.br');
      await wrapper.get('[data-base-adicionar] form').trigger('submit');
      await flushPromises();

      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/create', {
        agentId: 90,
        descriptor: { url: 'https://loja.com.br/', kind: 'knowledge' },
      });
      const material = wrapper.get('[data-conversa] [data-material]');
      expect(material.text()).toContain('loja.com.br');
      expect(material.find('.i-lucide-globe').exists()).toBe(true);
      wrapper.unmount();
    });

    it('removing in the box asks first, then leaves the conversation and the base', async () => {
      const wrapper = await montar();
      comRascunho();
      await flushPromises();
      await wrapper.get('[data-base-adicionar-botao]').trigger('click');
      await escolher(wrapper.get('[data-base-seletor]'), pdf('Cardápio.pdf'));
      await flushPromises();

      await wrapper.get('[data-base] [aria-haspopup]').trigger('click');
      await flushPromises();
      corpo().querySelector('[data-base] [role="menuitem"]').click();
      await flushPromises();
      expect(naConversa(wrapper)).toEqual(['Cardápio']);
      expect(ordem).not.toContain('autonomiaSources/remove');

      await wrapper.get('[data-sim-tirar]').trigger('click');
      await flushPromises();
      expect(naConversa(wrapper)).toEqual([]);
      expect(naCaixa()).toEqual([]);
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/remove', {
        agentId: 90,
        sourceId: 41,
      });
      wrapper.unmount();
    });

    it('continuing a draft brings back its base into the box, not into the conversation', async () => {
      prepararStore({ agente: { ...AGENTE, has_instruction: false } });
      responder('autonomiaSources/fetch', [
        {
          id: 5,
          source_type: 'file',
          reference: 'Antigo.pdf',
          status: 'ready',
          review: { status: 'accepted' },
        },
      ]);
      const wrapper = await montar({ query: { agente: '90' } });
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/fetch', {
        agentId: 90,
      });
      expect(naCaixa().join('|')).toContain('Antigo.pdf');
      expect(naConversa(wrapper)).toEqual([]);
      // Com nome (Duda), o título leva o nome.
      expect(wrapper.get('[data-base] h2').text()).toBe(
        'AGENTS.JORNADA.CRIAR.BASE.TITULO'
      );
      wrapper.unmount();
    });

    it('the team copilot also has its base in Conte (#1494)', async () => {
      const wrapper = await montar({ query: { atuacao: 'interno' } });
      expect(wrapper.find('[data-exemplo-copiloto]').exists()).toBe(true);
      expect(wrapper.find('[data-exemplo] [data-base]').exists()).toBe(true);
      expect(wrapper.find('[data-base-adicionar-botao]').exists()).toBe(true);
      wrapper.unmount();
    });

    it('a view-only seat sees the base without any writing action', async () => {
      permissao.gerenciar = false;
      const wrapper = await montar();
      expect(wrapper.find('[data-base]').exists()).toBe(true);
      expect(wrapper.find('[data-base-adicionar-botao]').exists()).toBe(false);
      expect(wrapper.find('[data-base-seletor]').exists()).toBe(false);
      wrapper.unmount();
    });

    it('on the phone, "Base" next to "See an example" opens the box in a drawer, only in Conte', async () => {
      const wrapper = await montar({ celular: true });
      expect(wrapper.find('[data-exemplo]').exists()).toBe(false);
      const botao = wrapper.get('[data-abrir-base]');
      expect(botao.classes()).toContain('min-h-11');
      expect(botao.attributes('aria-label')).toBe(
        'AGENTS.JORNADA.CRIAR.BASE.BOTAO_ARIA'
      );
      await botao.trigger('click');
      await flushPromises();
      const gaveta = corpo().querySelector('[role="dialog"]');
      expect(gaveta.textContent).toContain('AGENTS.JORNADA.CRIAR.BASE.TITULO');
      expect(gaveta.querySelector('[data-base]')).not.toBeNull();
      // A conversa continua ali atrás, inteira.
      expect(wrapper.find('[data-conversa]').exists()).toBe(true);

      // A conversa fechou e a tela ainda é o Conte: a base continua na barra, ao lado de "Ver como";
      // a gaveta fecha quando a etapa vira Confira.
      conversaFecha();
      await flushPromises();
      expect(wrapper.find('[data-abrir-base]').exists()).toBe(true);
      expect(wrapper.find('[data-ver-exemplo]').exists()).toBe(false);
      await wrapper.get('[data-ver-como]').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-confira]').exists()).toBe(true);
      expect(corpo().querySelector('[data-base]')).toBeNull();
      wrapper.unmount();
    });
  });

  describe('Agente da equipe (#1433, tema 13)', () => {
    // 11: Bia atende primeiro (atendendo); 10: livre (leitura antiga, sem so_de_pessoas); 12: Leo parado;
    // 13: outro robô; 14: só de pessoas (#1433).
    const L2_EQUIPE = [
      {
        inbox_id: 10,
        name: 'WhatsApp da Loja',
        channel_type: 'Channel::Whatsapp',
        occupied_by: null,
        areas: [],
      },
      {
        inbox_id: 11,
        name: 'WhatsApp do Centro',
        channel_type: 'Channel::Whatsapp',
        occupied_by: {
          kind: 'agent',
          agent_id: 9,
          agent_name: 'Bia',
          operating: true,
          caixas: 1,
        },
        areas: [],
      },
      {
        inbox_id: 12,
        name: 'Instagram',
        channel_type: 'Channel::Instagram',
        occupied_by: {
          kind: 'agent',
          agent_id: 8,
          agent_name: 'Leo',
          operating: false,
          caixas: 1,
        },
        areas: [],
      },
      {
        inbox_id: 13,
        name: 'Site',
        channel_type: 'Channel::WebWidget',
        occupied_by: { kind: 'external' },
        so_de_pessoas: false,
        areas: [],
      },
      {
        inbox_id: 14,
        name: 'WhatsApp da Recepção',
        channel_type: 'Channel::Whatsapp',
        occupied_by: null,
        so_de_pessoas: true,
        areas: [],
      },
    ];
    const DEPOIS = L2_EQUIPE.map(canal =>
      canal.inbox_id === 11
        ? {
            ...canal,
            areas: [{ agent_id: 90, agent_name: 'Duda', operating: true }],
          }
        : canal
    );

    const ligarFase2 = (ligada = true) => {
      store.state['accounts/getAccount'] = () => ({
        id: 1,
        name: 'Loja da Ana',
        autonomia_agents_fase2: ligada,
      });
    };

    beforeEach(() => {
      ligarFase2();
      jornada.canaisOcupados.mockResolvedValue({
        data: { payload: L2_EQUIPE },
      });
      canaisApi.connect.mockImplementation(async (id, inbox, opcoes) => {
        ordem.push(`post:${id}:${inbox}:${opcoes?.papel || '-'}`);
        ligadoNoServidor = true;
        jornada.canaisOcupados.mockResolvedValue({ data: { payload: DEPOIS } });
      });
      // O servidor devolve o agente da equipe ligado com `na_equipe`.
      const original = store.dispatch.getMockImplementation();
      store.dispatch.mockImplementation(async (acao, dados) => {
        const lido = await original(acao, dados);
        if (acao !== 'autonomiaAgents/show' || !ligadoNoServidor) return lido;
        const naEquipe = { ...lido, na_equipe: true };
        store.state['autonomiaAgents/getRecords'] = [naEquipe];
        return naEquipe;
      });
    });

    const opcao = valor =>
      document.body.querySelector(`[data-opcao="${valor}"]`);
    const clicar = async elemento => {
      elemento.click();
      await flushPromises();
    };
    const seguir = () =>
      clicar(document.body.querySelector('[data-seguir-equipe]'));
    const passo = () =>
      document.body.querySelector('[data-equipe-canais]')?.dataset.passo;
    const comecou = () =>
      store.dispatch.mock.calls.some(
        ([acao]) => acao === 'autonomiaBuildThreads/start'
      );

    it('opens with the channel steps, before the conversation; blocked inboxes say why', async () => {
      const wrapper = await montar({ query: { papel: 'area' } });

      expect(wrapper.find('[data-criar-onde]').exists()).toBe(true);
      expect(passo()).toBe('canais');
      expect(comecou()).toBe(false);
      expect(wrapper.find('[data-conversa]').exists()).toBe(false);
      expect(opcao(11).getAttribute('aria-disabled')).toBeNull();
      expect(opcao(11).textContent).toContain(
        'AGENTS.JORNADA.EQUIPE.PRINCIPAL'
      );
      [10, 12, 13].forEach(valor => {
        expect(opcao(valor).getAttribute('aria-disabled')).toBe('true');
        const motivo = opcao(valor).querySelector('[data-motivo]');
        expect(opcao(valor).getAttribute('aria-describedby')).toBe(motivo.id);
      });
      expect(opcao(10).textContent).toContain(
        'AGENTS.JORNADA.EQUIPE.SEM_PRINCIPAL'
      );
      expect(opcao(13).textContent).toContain(
        'AGENTS.JORNADA.EQUIPE.OUTRO_ROBO'
      );
      expect(opcao(12).textContent).toContain(
        'AGENTS.JORNADA.EQUIPE.PRINCIPAL_PARADO'
      );
      // Bloqueado não marca; sem escolha, "Continuar" não anda.
      await clicar(opcao(10));
      expect(opcao(10).getAttribute('aria-checked')).toBe('false');
      await seguir();
      expect(passo()).toBe('canais');
      expect(document.body.querySelector('select')).toBeNull();
      wrapper.unmount();
    });

    it('an inbox served only by people can be chosen, says so, and "Confira" says new conversations stay with people', async () => {
      const wrapper = await montar({ query: { papel: 'area' } });
      expect(opcao(14).getAttribute('aria-disabled')).toBeNull();
      expect(opcao(14).querySelector('[data-motivo]')).toBeNull();
      expect(opcao(14).textContent).toContain(
        'AGENTS.JORNADA.EQUIPE.SO_PESSOAS_SEM_NOME'
      );

      await clicar(opcao(14));
      expect(opcao(14).getAttribute('aria-checked')).toBe('true');
      await seguir();
      expect(passo()).toBe('confira');
      const confira = document.body.querySelector('[data-confira-equipe]');
      expect(confira.textContent).toContain('WhatsApp da Recepção');
      expect(confira.textContent).toContain(
        'AGENTS.JORNADA.EQUIPE.AVISO_PESSOAS_SEM_NOME'
      );
      await seguir();
      expect(router.replace).toHaveBeenCalledWith({
        query: { papel: 'area', caixas: '14' },
      });
      expect(wrapper.get('[data-onde-criacao]').text()).toContain(
        'AGENTS.JORNADA.ONDE.RECEBE_PESSOAS'
      );
      wrapper.unmount();
    });

    it('"Confira como fica" speaks of "the agent you are creating", then the choice goes to the URL and the conversation starts', async () => {
      const wrapper = await montar({ query: { papel: 'area' } });
      await clicar(opcao(11));
      await seguir();
      expect(passo()).toBe('confira');
      const confira = document.body.querySelector('[data-confira-equipe]');
      expect(confira.textContent).toContain('WhatsApp do Centro');
      expect(confira.textContent).toContain(
        'AGENTS.JORNADA.EQUIPE.AVISO_SEM_NOME'
      );
      expect(comecou()).toBe(false);

      await seguir();
      expect(router.replace).toHaveBeenCalledWith({
        query: { papel: 'area', caixas: '11' },
      });
      expect(wrapper.find('[data-criar-onde]').exists()).toBe(false);
      expect(comecou()).toBe(true);
      expect(canaisApi.connect).not.toHaveBeenCalled();
      const onde = wrapper.get('[data-onde-criacao]');
      expect(onde.text()).toContain('WhatsApp do Centro');
      expect(onde.text()).toContain('AGENTS.JORNADA.ONDE.RECEBE');

      // O rascunho nasce: a URL guarda papel e caixas junto do agente (F5).
      store.state['autonomiaBuildThreads/getThread'] = { id: 7, agent_id: 90 };
      await flushPromises();
      expect(router.replace).toHaveBeenLastCalledWith({
        query: { papel: 'area', caixas: '11', agente: '90' },
      });
      wrapper.unmount();
    });

    it('back from the first step, with nothing chosen, returns to the "Criar agente" page', async () => {
      const wrapper = await montar({ query: { papel: 'area' } });
      await clicar(document.body.querySelector('[data-voltar-equipe]'));
      expect(router.replace).toHaveBeenCalledWith({ query: {} });
      wrapper.unmount();
    });

    it('after F5, does not ask the channel again: "Começar a trabalhar" links as team and opens Pronto', async () => {
      const wrapper = await montar({
        query: { papel: 'area', caixas: '11', agente: '90' },
      });
      expect(wrapper.find('[data-criar-onde]').exists()).toBe(false);
      expect(wrapper.get('[data-comecar] button').text()).toBe(
        'AGENTS.JORNADA.EQUIPE.COMECAR'
      );
      expect(wrapper.get('[data-comecar]').text()).toContain(
        'AGENTS.JORNADA.EQUIPE.COMECAR_TEXTO'
      );

      await wrapper.get('[data-comecar] button').trigger('click');
      await flushPromises();
      expect(document.body.querySelector('[data-comece]')).toBeNull();
      expect(document.body.querySelector('[data-equipe-canais]')).toBeNull();
      expect(ordem).toContain('post:90:11:area');
      expect(canaisApi.connect).toHaveBeenCalledWith(90, 11, { papel: 'area' });
      expect(
        store.dispatch.mock.calls.some(
          ([acao, dados]) =>
            acao === 'autonomiaAgents/update' && dados?.status === 'active'
        )
      ).toBe(false);
      expect(router.replace).toHaveBeenLastCalledWith({
        query: { papel: 'area', caixas: '11', agente: '90', etapa: 'pronto' },
      });
      expect(wrapper.get('#pronto-titulo').text()).toBe(
        'AGENTS.JORNADA.ONDE.PRONTO_TITULO'
      );
      const onde = wrapper.get('[data-onde-pronto]');
      expect(onde.text()).toContain('WhatsApp do Centro');
      expect(onde.text()).toContain('AGENTS.JORNADA.ONDE.RECEBE');
      // Sem funis por enquanto: nenhum botão de escolher assuntos.
      expect(onde.find('a').exists()).toBe(false);
      expect(onde.find('button').exists()).toBe(false);
      wrapper.unmount();
    });

    it('"Alterar" goes back to the steps with the chosen channel marked', async () => {
      const wrapper = await montar({
        query: { papel: 'area', caixas: '11', agente: '90' },
      });
      await wrapper.get('[data-alterar-onde]').trigger('click');
      await flushPromises();
      expect(passo()).toBe('canais');
      expect(opcao(11).getAttribute('aria-checked')).toBe('true');
      wrapper.unmount();
    });

    it('shows the server reason and offers to choose again when the link is refused', async () => {
      canaisApi.connect.mockRejectedValue({
        response: { data: { error: 'Ninguém atende primeiro em X agora.' } },
      });
      const wrapper = await montar({
        query: { papel: 'area', caixas: '11', agente: '90' },
      });
      await wrapper.get('[data-comecar] button').trigger('click');
      await flushPromises();

      const erro = wrapper.get('[data-erro-equipe]');
      expect(erro.text()).toContain('Ninguém atende primeiro em X agora.');
      expect(wrapper.find('#pronto-titulo').exists()).toBe(false);
      await erro.get('button').trigger('click');
      await flushPromises();
      expect(passo()).toBe('canais');
      wrapper.unmount();
    });

    it('without the Fase 2, ?papel=area is the normal creation: no steps, Comece picks one inbox', async () => {
      ligarFase2(false);
      jornada.canaisOcupados.mockResolvedValue({ data: { payload: L2 } });
      const nova = await montar({ query: { papel: 'area' } });
      expect(nova.find('[data-criar-onde]').exists()).toBe(false);
      expect(comecou()).toBe(true);
      nova.unmount();

      const wrapper = await montar({ query: { papel: 'area', agente: '90' } });
      expect(wrapper.get('[data-comecar] button').text()).toBe(
        'AGENTS.JORNADA.CRIAR.CONFIRA.COMECAR_NO'
      );
      expect(wrapper.find('[data-onde-criacao]').exists()).toBe(false);
      wrapper.unmount();
    });

    it('partial failure, then "choose again" leaving out the one that entered, then F5: the retry enters the rest and leaves it', async () => {
      const VENDAS = {
        inbox_id: 15,
        name: 'WhatsApp Vendas',
        channel_type: 'Channel::Whatsapp',
        occupied_by: {
          kind: 'agent',
          agent_id: 3,
          agent_name: 'Sofia',
          operating: true,
          caixas: 1,
        },
        areas: [],
      };
      let leitura = [...L2_EQUIPE, VENDAS];
      jornada.canaisOcupados.mockImplementation(async () => ({
        data: { payload: leitura },
      }));
      const recusa = {
        response: { data: { error: 'Ninguém atende primeiro em Vendas.' } },
      };
      canaisApi.connect.mockImplementation(async (id, inbox, opcoes) => {
        ordem.push(`post:${id}:${inbox}:${opcoes?.papel}`);
        if (inbox === 15) throw recusa;
        ligadoNoServidor = true;
        leitura = leitura.map(canal =>
          canal.inbox_id === inbox
            ? { ...canal, areas: [{ agent_id: id, agent_name: 'Duda' }] }
            : canal
        );
      });
      canaisApi.disconnect.mockImplementation(async (id, inbox) => {
        ordem.push(`delete:${id}:${inbox}`);
        leitura = leitura.map(canal =>
          canal.inbox_id === inbox ? { ...canal, areas: [] } : canal
        );
      });

      const wrapper = await montar({
        query: { papel: 'area', caixas: '11,15', agente: '90' },
      });
      await wrapper.get('[data-comecar] button').trigger('click');
      await flushPromises();
      expect(ordem).toEqual(
        expect.arrayContaining(['post:90:11:area', 'post:90:15:area'])
      );
      expect(wrapper.get('[data-erro-equipe]').text()).toContain(
        'Ninguém atende primeiro em Vendas.'
      );
      expect(wrapper.find('#pronto-titulo').exists()).toBe(false);

      // "Escolher os canais de novo": tira a 11, que já tinha entrado.
      await wrapper.get('[data-erro-equipe] button').trigger('click');
      await flushPromises();
      expect(opcao(11).getAttribute('aria-checked')).toBe('true');
      await clicar(opcao(11));
      await seguir();
      await seguir();
      expect(router.replace).toHaveBeenLastCalledWith({
        query: { papel: 'area', caixas: '15', agente: '90', etapa: 'confira' },
      });
      wrapper.unmount();

      // F5, e agora Vendas aceita: entra na 15 e sai da 11, que a tela não mostra mais.
      ordem.length = 0;
      canaisApi.connect.mockImplementation(async (id, inbox, opcoes) => {
        ordem.push(`post:${id}:${inbox}:${opcoes?.papel}`);
      });
      const depoisDoF5 = await montar({
        query: { papel: 'area', caixas: '15', agente: '90' },
      });
      await depoisDoF5.get('[data-comecar] button').trigger('click');
      await flushPromises();
      expect(
        ordem.filter(
          item => item.startsWith('post:') || item.startsWith('delete:')
        )
      ).toEqual(['post:90:15:area', 'delete:90:11']);
      expect(depoisDoF5.get('[data-onde-pronto]').text()).toContain(
        'WhatsApp Vendas'
      );
      expect(depoisDoF5.get('[data-onde-pronto]').text()).not.toContain(
        'WhatsApp do Centro'
      );
      depoisDoF5.unmount();
    });

    it('opens the steps when the account (and the Fase 2) reaches the store after the page', async () => {
      ligarFase2(false);
      const wrapper = await montar({ query: { papel: 'area' } });
      expect(wrapper.find('[data-criar-onde]').exists()).toBe(false);

      ligarFase2(true);
      await flushPromises();
      expect(wrapper.find('[data-criar-onde]').exists()).toBe(true);
      expect(passo()).toBe('canais');
      wrapper.unmount();
    });
  });

  // Tema 14 (#1434) — "Ajuda outros agentes": antes da conversa, quem ele vai ajudar (com o aviso) e quando
  // chamar; a conversa abre com papel ajudante; "Começar a ajudar" grava o PUT /ajuda e liga, sem canal.
  describe('Ajuda outros agentes (tema 14)', () => {
    const CONTA = [
      {
        id: 3,
        name: 'Clara',
        status: 'active',
        enabled: true,
        actuation: 'external',
        agent_type: 'support',
      },
      {
        id: 4,
        name: 'Bruno',
        status: 'paused',
        enabled: false,
        actuation: 'external',
        agent_type: 'sdr',
      },
      {
        id: 5,
        name: 'Ana',
        status: 'active',
        enabled: true,
        actuation: 'internal',
        agent_type: 'custom',
      },
      {
        id: 6,
        name: 'Lia',
        status: 'active',
        enabled: true,
        actuation: 'external',
        agent_type: 'insurance_quote',
      },
    ];
    const DUDA = {
      ...AGENTE,
      agent_type: 'custom',
      actuation: 'internal',
      ajudante: true,
      ajuda: [],
    };
    const QUANDO = 'Quando a dúvida for de troca';

    const ligarFase2 = (ligada = true) => {
      store.state['accounts/getAccount'] = () => ({
        id: 1,
        name: 'Loja da Ana',
        autonomia_agents_fase2: ligada,
      });
    };

    const prepararAjudante = ({ agente = DUDA } = {}) => {
      prepararStore({ agente });
      ligarFase2();
      agentesApi.updateAjuda.mockReset();
      agentesApi.updateAjuda.mockImplementation(async () => {
        ordem.push('put:ajuda');
        return {
          data: { quando: QUANDO, principais: [{ id: 3, name: 'Clara' }] },
        };
      });
      const original = store.dispatch.getMockImplementation();
      store.dispatch.mockImplementation(async (acao, dados) => {
        if (acao === 'autonomiaAgents/get') {
          ordem.push(acao);
          const proprio = store.state['autonomiaAgents/getRecords'].filter(
            item => item.id === 90
          );
          store.state['autonomiaAgents/getRecords'] = [...CONTA, ...proprio];
          return null;
        }
        return original(acao, dados);
      });
    };

    beforeEach(() => {
      jornada.canaisOcupados.mockReset();
      jornada.canaisOcupados.mockResolvedValue({ data: { payload: [] } });
    });

    const clicar = async elemento => {
      elemento.click();
      await flushPromises();
    };
    const opcao = valor =>
      document.body.querySelector(`[data-opcao="${valor}"]`);
    const seguir = () =>
      clicar(document.body.querySelector('[data-seguir-ajudante]'));
    const passo = () =>
      document.body.querySelector('[data-ajudante-passos]')?.dataset.passo;
    const inicios = () =>
      store.dispatch.mock.calls.filter(
        ([acao]) => acao === 'autonomiaBuildThreads/start'
      );
    const escrever = async texto => {
      const campo = document.body.querySelector('[data-quando]');
      campo.value = texto;
      campo.dispatchEvent(new Event('input'));
      await flushPromises();
    };

    it('opens with "who it will help" before the conversation: only customer agents, the quote one locked, and the warning', async () => {
      prepararAjudante();
      const wrapper = await montar({ query: { papel: 'ajudante' } });

      expect(wrapper.find('[data-criar-ajuda]').exists()).toBe(true);
      expect(passo()).toBe('quem');
      expect(inicios()).toHaveLength(0);
      expect(wrapper.find('[data-conversa]').exists()).toBe(false);
      expect(ordem).toContain('autonomiaAgents/get');
      // Ajudante não tem canal: nada de ler as caixas.
      expect(jornada.canaisOcupados).not.toHaveBeenCalled();
      expect(opcao(3)).not.toBeNull();
      expect(opcao(4)).not.toBeNull();
      expect(opcao(5)).toBeNull();
      expect(opcao(6).getAttribute('aria-disabled')).toBe('true');
      expect(opcao(6).textContent).toContain(
        'AGENTS.JORNADA.AJUDANTE.QUEM.COTACAO'
      );
      expect(
        document.body.querySelector('[data-aviso-ajudante]').textContent
      ).toContain('AGENTS.JORNADA.AJUDANTE.AVISO_SEM_NOME');
      await seguir();
      expect(passo()).toBe('quem');
      expect(document.body.querySelector('select')).toBeNull();
      wrapper.unmount();
    });

    it('the choice goes to the URL, then the conversation opens as a helper (internal, papel ajudante)', async () => {
      prepararAjudante();
      const wrapper = await montar({ query: { papel: 'ajudante' } });
      await clicar(opcao(3));
      await seguir();
      expect(passo()).toBe('quando');
      await seguir();
      expect(passo()).toBe('quando');
      await escrever(QUANDO);
      await seguir();

      expect(router.replace).toHaveBeenCalledWith({
        query: { papel: 'ajudante', ajuda: '3', quando: QUANDO },
      });
      expect(wrapper.find('[data-criar-ajuda]').exists()).toBe(false);
      expect(inicios()).toHaveLength(1);
      expect(inicios()[0][1]).toEqual({
        type: 'custom',
        actuation: 'internal',
        with_knowledge: true,
        papel: 'ajudante',
      });
      const topo = wrapper.get('[data-ajuda-criacao]');
      expect(topo.text()).toContain(
        'AGENTS.JORNADA.AJUDANTE.QUEM_AJUDA_SEM_NOME'
      );
      expect(topo.text()).toContain('AGENTS.JORNADA.ONDE.AJUDA');
      expect(topo.text()).toContain('AGENTS.JORNADA.AJUDANTE.QUANDO.RESUMO');
      expect(wrapper.get('[data-intro]').text()).toBe(
        'AGENTS.JORNADA.CRIAR.CONTE.INTRO_AJUDANTE'
      );
      expect(wrapper.get('[data-exemplo]').text()).toContain(
        'AGENTS.JORNADA.CRIAR.EXEMPLO.AJUDANTE'
      );

      // O rascunho nasce: a URL guarda o papel e a escolha junto do agente (F5).
      store.state['autonomiaBuildThreads/getThread'] = { id: 7, agent_id: 90 };
      await flushPromises();
      expect(router.replace).toHaveBeenLastCalledWith({
        query: { papel: 'ajudante', ajuda: '3', quando: QUANDO, agente: '90' },
      });
      wrapper.unmount();
    });

    it('after F5, does not ask again: "Começar a ajudar" saves who it helps, then turns it on, without any channel', async () => {
      prepararAjudante();
      const wrapper = await montar({
        query: { papel: 'ajudante', ajuda: '3', quando: QUANDO, agente: '90' },
      });
      expect(wrapper.find('[data-criar-ajuda]').exists()).toBe(false);
      const comecar = wrapper.get('[data-comecar]');
      expect(comecar.get('button').text()).toBe(
        'AGENTS.JORNADA.AJUDANTE.COMECAR'
      );
      expect(comecar.text()).toContain('AGENTS.JORNADA.AJUDANTE.COMECAR_TEXTO');
      expect(wrapper.text()).toContain(
        'AGENTS.JORNADA.CRIAR.CONFIRA.TITULO_AJUDANTE'
      );

      await comecar.get('button').trigger('click');
      await flushPromises();

      expect(agentesApi.updateAjuda).toHaveBeenCalledWith(90, {
        principalIds: [3],
        quando: QUANDO,
      });
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
        id: 90,
        enabled: true,
        status: 'active',
      });
      // Grava o vínculo antes de ligar: nunca um ajudante ligado sem ninguém para ajudar.
      expect(ordem.indexOf('put:ajuda')).toBeLessThan(
        ordem.indexOf('autonomiaAgents/update')
      );
      expect(canaisApi.connect).not.toHaveBeenCalled();
      expect(document.body.querySelector('[data-comece]')).toBeNull();
      expect(wrapper.get('#pronto-titulo').text()).toBe(
        'AGENTS.JORNADA.CRIAR.PRONTO.TITULO_AJUDANTE'
      );
      const pronto = wrapper.get('[data-ajuda-pronto]');
      expect(pronto.text()).toContain('AGENTS.JORNADA.AJUDANTE.QUEM_AJUDA');
      expect(pronto.text()).toContain('AGENTS.JORNADA.AJUDANTE.QUANDO.RESUMO');
      expect(router.replace).toHaveBeenLastCalledWith({
        query: {
          papel: 'ajudante',
          ajuda: '3',
          quando: QUANDO,
          agente: '90',
          etapa: 'pronto',
        },
      });
      wrapper.unmount();
    });

    it('shows the server reason and offers to choose again when the link is refused; the agent stays off', async () => {
      prepararAjudante();
      agentesApi.updateAjuda.mockRejectedValue({
        response: {
          status: 422,
          data: { error: 'Escolha agentes desta conta.' },
        },
      });
      const wrapper = await montar({
        query: { papel: 'ajudante', ajuda: '3', quando: QUANDO, agente: '90' },
      });
      await wrapper.get('[data-comecar] button').trigger('click');
      await flushPromises();

      const erro = wrapper.get('[data-erro-ajuda]');
      expect(erro.text()).toContain('Escolha agentes desta conta.');
      expect(erro.text()).toContain('AGENTS.JORNADA.AJUDANTE.ERRO_GARANTIA');
      expect(
        store.dispatch.mock.calls.some(
          ([acao]) => acao === 'autonomiaAgents/update'
        )
      ).toBe(false);
      expect(wrapper.find('#pronto-titulo').exists()).toBe(false);

      await erro.get('button').trigger('click');
      await flushPromises();
      expect(passo()).toBe('quem');
      expect(opcao(3).getAttribute('aria-checked')).toBe('true');
      wrapper.unmount();
    });

    it('saves only the chosen agents that can still be helped', async () => {
      prepararAjudante();
      const wrapper = await montar({
        query: {
          papel: 'ajudante',
          ajuda: '3,6,5,99',
          quando: QUANDO,
          agente: '90',
        },
      });
      await wrapper.get('[data-comecar] button').trigger('click');
      await flushPromises();
      expect(agentesApi.updateAjuda).toHaveBeenCalledWith(90, {
        principalIds: [3],
        quando: QUANDO,
      });
      wrapper.unmount();
    });

    it('with none of the chosen agents still valid, goes back to the steps without saving nor turning on', async () => {
      prepararAjudante();
      const wrapper = await montar({
        query: {
          papel: 'ajudante',
          ajuda: '6,5',
          quando: QUANDO,
          agente: '90',
        },
      });
      await wrapper.get('[data-comecar] button').trigger('click');
      await flushPromises();
      expect(agentesApi.updateAjuda).not.toHaveBeenCalled();
      expect(
        store.dispatch.mock.calls.some(
          ([acao]) => acao === 'autonomiaAgents/update'
        )
      ).toBe(false);
      expect(passo()).toBe('quem');
      wrapper.unmount();
    });

    it('a draft born as helper stays a helper without the Fase 2: "Começar" is blocked with the reason, never turned on as copilot', async () => {
      prepararAjudante();
      ligarFase2(false);
      const wrapper = await montar({
        query: { papel: 'ajudante', ajuda: '3', quando: QUANDO, agente: '90' },
      });
      expect(wrapper.find('[data-criar-ajuda]').exists()).toBe(false);
      expect(wrapper.get('[data-ajuda-bloqueado]').text()).toContain(
        'AGENTS.JORNADA.AJUDANTE.SEM_FASE2'
      );
      expect(wrapper.find('[data-confira]').exists()).toBe(true);
      expect(wrapper.find('[data-comecar]').exists()).toBe(false);
      expect(wrapper.text()).not.toContain(
        'AGENTS.JORNADA.CRIAR.CONFIRA.COMECAR_COPILOTO'
      );
      expect(wrapper.find('[data-alterar-ajuda]').exists()).toBe(false);
      expect(agentesApi.updateAjuda).not.toHaveBeenCalled();
      expect(
        store.dispatch.mock.calls.some(
          ([acao]) => acao === 'autonomiaAgents/update'
        )
      ).toBe(false);
      wrapper.unmount();
    });

    it('"Alterar" goes back to the steps with the choice marked', async () => {
      prepararAjudante();
      const wrapper = await montar({
        query: { papel: 'ajudante', ajuda: '3', quando: QUANDO, agente: '90' },
      });
      await wrapper.get('[data-alterar-ajuda]').trigger('click');
      await flushPromises();
      expect(passo()).toBe('quem');
      expect(opcao(3).getAttribute('aria-checked')).toBe('true');
      expect(
        document.body.querySelector('[data-aviso-ajudante]').textContent
      ).toContain('AGENTS.JORNADA.AJUDANTE.AVISO');
      wrapper.unmount();
    });

    it('back from the first step, with nothing chosen, returns to the "Criar agente" page', async () => {
      prepararAjudante();
      const wrapper = await montar({ query: { papel: 'ajudante' } });
      await clicar(document.body.querySelector('[data-voltar-ajudante]'));
      expect(router.replace).toHaveBeenCalledWith({ query: {} });
      wrapper.unmount();
    });

    it('a helper draft continued from the list (only ?agente=) goes back to the steps', async () => {
      prepararAjudante({ agente: { ...DUDA, has_instruction: false } });
      const wrapper = await montar({ query: { agente: '90' } });
      expect(wrapper.find('[data-criar-ajuda]').exists()).toBe(true);
      expect(passo()).toBe('quem');
      wrapper.unmount();
    });

    it('without the Fase 2, ?papel=ajudante is the normal creation: no steps, no papel in the start', async () => {
      prepararAjudante();
      ligarFase2(false);
      const wrapper = await montar({ query: { papel: 'ajudante' } });
      expect(wrapper.find('[data-criar-ajuda]').exists()).toBe(false);
      expect(inicios()).toHaveLength(1);
      expect(inicios()[0][1]).toEqual({
        type: 'custom',
        actuation: 'external',
        with_knowledge: true,
      });
      wrapper.unmount();
    });

    it('keeps the team copilot as it was: internal start without papel, team questions and its own Começar', async () => {
      prepararAjudante({ agente: { ...AGENTE, actuation: 'internal' } });
      const wrapper = await montar({ query: { atuacao: 'interno' } });
      expect(wrapper.find('[data-criar-ajuda]').exists()).toBe(false);
      expect(inicios()[0][1]).toEqual({
        type: 'custom',
        actuation: 'internal',
        with_knowledge: true,
      });
      conversaFecha();
      store.state['autonomiaAgents/getRecords'] = [
        { ...AGENTE, actuation: 'internal' },
      ];
      await flushPromises();
      expect(wrapper.get('[data-comecar] button').text()).toBe(
        'AGENTS.JORNADA.CRIAR.CONFIRA.COMECAR_COPILOTO'
      );
      expect(wrapper.find('[data-ajuda-criacao]').exists()).toBe(false);
      wrapper.unmount();
    });
  });

  // #2881 — agente pronto por ramo de seguro (`?ramo=<chave>`): a tela faz a primeira pergunta e a conversa abre com a
  // resposta, levando `modelo`. No Confira entra o que o agente já traz, com as listas do servidor; cada mudança grava
  // a lista inteira. Rascunho reaberto (sem conversa) lê o modelo do próprio agente e grava por ele.
  describe('Agente pronto por ramo de seguro (#2881)', () => {
    const MODELO = {
      chave: 'seguro_garantia',
      ramo: 'Seguro garantia',
      nome_padrao: 'Assistente de Seguro Garantia',
      seguradoras_sugeridas: 'Junto Seguros e Pottencial',
      perguntas: [
        { id: 'p1', texto: 'Qual o CNPJ da empresa?', tirada: false },
        { id: 'p2', texto: 'Qual o valor da garantia?', tirada: false },
      ],
      documentos: [{ id: 'd1', texto: 'Edital ou contrato.', tirada: false }],
      ferramentas: [
        { fonte: 'cnpj', usar_quando: 'Use quando vier o CNPJ da empresa.' },
        { fonte: 'cep', usar_quando: 'Use quando vier o CEP da obra.' },
      ],
      tambem: [{ fonte: 'cidades', usar_quando: 'Use quando vier a cidade.' }],
      premium: ['certidoes_empresa'],
      teste: ['O que é seguro garantia?', 'Quanto custa?'],
    };
    const fontesDeAntes = vitrine.fontes.value;
    const ligarConstrutor = () => {
      store.state['accounts/getAccount'] = () => ({
        id: 1,
        name: 'Loja da Ana',
        features: {
          agente_ferramentas_prontas: true,
          agente_ferramentas_prontas_vitrine: true,
          agente_ferramentas_prontas_construtor: true,
        },
      });
    };
    const modeloDaConversa = (modelo = MODELO) => {
      store.state['autonomiaBuildThreads/getModeloPronto'] = modelo;
    };
    // A conversa de um ramo já fechada, com o modelo que o servidor mandou.
    const noConfira = async () => {
      const wrapper = await montar({ query: { ramo: 'seguro_garantia' } });
      ligarConstrutor();
      modeloDaConversa();
      conversaFecha();
      await flushPromises();
      return wrapper;
    };
    const abrirLinha = async (wrapper, linha) => {
      await wrapper.get(`[data-linha="${linha}"] button`).trigger('click');
      return corpo().querySelector('[role="dialog"]');
    };

    beforeEach(() => {
      vitrine.fontes.value = ['cnpj', 'cep', 'cidades'];
      vitrine.carregar.mockReset().mockResolvedValue();
      vitrine.incluir.mockReset().mockResolvedValue({});
      vitrine.tem.mockReset().mockReturnValue(false);
      prontasApi.dispensar.mockReset().mockResolvedValue({});
    });
    afterEach(() => {
      vitrine.fontes.value = fontesDeAntes;
      permissao.ferramentas = null;
    });

    it('the screen asks the first question itself, with the example of the line, and opens nothing on the server', async () => {
      const wrapper = await montar({ query: { ramo: 'seguro_garantia' } });

      expect(ordem).not.toContain('autonomiaBuildThreads/start');
      expect(wrapper.get('h1').text()).toBe(
        'AGENTS.JORNADA.RAMOS.CRIAR.TITULO'
      );
      expect(wrapper.get('[data-fala="assistente"]').text()).toContain(
        'AGENTS.JORNADA.RAMOS.CRIAR.PERGUNTA_EMPRESA'
      );
      expect(
        secaoDaConversa(wrapper).get('textarea').attributes('placeholder')
      ).toBe('AGENTS.JORNADA.RAMOS.CRIAR.EXEMPLO_EMPRESA');
      const exemplo = wrapper.get('[data-exemplo]');
      expect(exemplo.text()).toContain(
        'AGENTS.JORNADA.RAMOS.ITENS.GARANTIA.CLIENTE'
      );
      expect(exemplo.find('[data-ja-sabe]').exists()).toBe(true);
      expect(wrapper.find('[data-ideias]').exists()).toBe(false);
      wrapper.unmount();
    });

    it('the first answer opens the conversation as a sales agent carrying `modelo`', async () => {
      const wrapper = await montar({ query: { ramo: 'seguro_garantia' } });
      const secao = secaoDaConversa(wrapper);

      await secao.get('textarea').setValue('Horizonte Seguros');
      await secao.get('form').trigger('submit');
      await flushPromises();

      expect(store.dispatch).toHaveBeenCalledWith(
        'autonomiaBuildThreads/start',
        {
          type: 'sdr',
          actuation: 'external',
          with_knowledge: true,
          modelo: 'seguro_garantia',
          message: 'Horizonte Seguros',
        }
      );
      wrapper.unmount();
    });

    it('once the draft exists the query keeps only ?agente=, and the block of the line still comes from the conversation', async () => {
      const wrapper = await noConfira();

      expect(rota.atual.query.agente).toBe('90');
      expect(rota.atual.query.ramo).toBeUndefined();
      expect(wrapper.find('[data-pronto-do-ramo]').exists()).toBe(true);
      wrapper.unmount();
    });

    it('on the second question, offers the insurers of the line and "decide later"', async () => {
      const wrapper = await montar({ query: { ramo: 'seguro_garantia' } });
      store.state['autonomiaBuildThreads/getThread'] = { id: 7, agent_id: 90 };
      modeloDaConversa();
      store.state['autonomiaBuildThreads/getMessages'] = [
        { role: 'user', content: 'Horizonte Seguros' },
        {
          role: 'assistant',
          content: 'Com quais seguradoras vocês trabalham?',
        },
      ];
      await flushPromises();

      expect(
        wrapper
          .get('[data-ideias]')
          .findAll('button')
          .map(botao => botao.text())
      ).toEqual([
        'Junto Seguros e Pottencial',
        'AGENTS.JORNADA.RAMOS.CRIAR.DECIDO_DEPOIS',
      ]);
      wrapper.unmount();
    });

    it('Confira shows what the agent brings instead of the generic tools box, and tests with the questions of the line', async () => {
      const wrapper = await noConfira();

      expect(wrapper.find('[data-ja-vem]').exists()).toBe(false);
      const bloco = wrapper.get('[data-pronto-do-ramo]');
      expect(
        bloco
          .findAll('[data-linha]')
          .map(linha => linha.attributes('data-linha'))
      ).toEqual(['perguntas', 'documentos', 'ferramentas']);
      expect(
        wrapper
          .get('[data-perguntas]')
          .findAll('button')
          .map(botao => botao.text())
      ).toEqual(MODELO.teste);
      wrapper.unmount();
    });

    it('removing a question patches the conversation with the whole list, and the screen follows the server answer', async () => {
      const wrapper = await noConfira();
      const gaveta = await abrirLinha(wrapper, 'perguntas');

      gaveta.querySelector('[data-item="p1"] [data-tirar-item]').click();
      await flushPromises();

      const tirada = [
        { ...MODELO.perguntas[0], tirada: true },
        MODELO.perguntas[1],
      ];
      expect(store.dispatch).toHaveBeenCalledWith(
        'autonomiaBuildThreads/mudarModeloPronto',
        { threadId: 7, listas: { perguntas: tirada } }
      );
      // Só o servidor muda a tela: antes da resposta, a lista é a de antes.
      expect(
        gaveta.querySelector('[data-item="p1"] [data-texto-do-item]').className
      ).not.toContain('line-through');
      modeloDaConversa({ ...MODELO, perguntas: tirada });
      await flushPromises();
      expect(
        gaveta.querySelector('[data-item="p1"] [data-texto-do-item]').className
      ).toContain('line-through');
      wrapper.unmount();
    });

    it('a refused change warns and leaves the list as the server has it', async () => {
      const wrapper = await noConfira();
      falharAcao(
        'autonomiaBuildThreads/mudarModeloPronto',
        Object.assign(new Error('422'), {
          response: { status: 422, data: { motivo: 'texto_invalido' } },
        })
      );
      const gaveta = await abrirLinha(wrapper, 'documentos');

      gaveta.querySelector('[data-item="d1"] [data-tirar-item]').click();
      await flushPromises();

      expect(alerta).toHaveBeenCalledWith(
        'AGENTS.JORNADA.RAMOS.CONFIRA.ERRO_AO_MUDAR'
      );
      expect(
        gaveta.querySelector('[data-item="d1"] [data-texto-do-item]').className
      ).not.toContain('line-through');
      expect(
        gaveta
          .querySelector('[data-item="d1"] [data-tirar-item]')
          .getAttribute('aria-disabled')
      ).toBeNull();
      wrapper.unmount();
    });

    it('the tools drawer changes the "comes with" list: remove, change the sentence and add the "also fits"', async () => {
      const wrapper = await noConfira();
      const gaveta = await abrirLinha(wrapper, 'ferramentas');

      expect(gaveta.querySelectorAll('[data-ferramenta]')).toHaveLength(2);
      gaveta
        .querySelector('[data-ferramenta="cnpj"] [data-tirar-ferramenta]')
        .click();
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith(
        'autonomiaBuildThreads/mudarModeloPronto',
        { threadId: 7, listas: { ferramentas: [MODELO.ferramentas[1]] } }
      );

      gaveta.querySelector('[data-incluir-tambem]').click();
      await flushPromises();
      expect(store.dispatch).toHaveBeenCalledWith(
        'autonomiaBuildThreads/mudarModeloPronto',
        {
          threadId: 7,
          listas: { ferramentas: [...MODELO.ferramentas, ...MODELO.tambem] },
        }
      );
      expect(
        gaveta.querySelector('[data-quer-tambem] a').getAttribute('href')
      ).toBe('/app/autonomia_agents_vitrine');
      wrapper.unmount();
    });

    it('without the tools key, the tools are only read and no change carries the tools list', async () => {
      permissao.ferramentas = false;
      const wrapper = await noConfira();
      const gaveta = await abrirLinha(wrapper, 'ferramentas');

      expect(gaveta.querySelectorAll('[data-quando]')).toHaveLength(2);
      expect(gaveta.querySelector('[data-tirar-ferramenta]')).toBeNull();
      expect(gaveta.querySelector('[data-alterar-quando]')).toBeNull();
      expect(gaveta.querySelector('[data-incluir-tambem]')).toBeNull();
      gaveta.querySelector('[data-fechar]').click();
      await flushPromises();

      const perguntas = await abrirLinha(wrapper, 'perguntas');
      perguntas.querySelector('[data-item="p1"] [data-tirar-item]').click();
      await flushPromises();

      const mudancas = store.dispatch.mock.calls.filter(
        ([acao]) => acao === 'autonomiaBuildThreads/mudarModeloPronto'
      );
      expect(mudancas).toHaveLength(1);
      expect(Object.keys(mudancas[0][1].listas)).toEqual(['perguntas']);
      wrapper.unmount();
    });

    it('"Start" includes each tool with the sentence of the line', async () => {
      const wrapper = await noConfira();

      await wrapper.get('[data-comecar] button').trigger('click');
      await flushPromises();

      expect(vitrine.incluir).toHaveBeenCalledTimes(2);
      expect(vitrine.incluir).toHaveBeenCalledWith({
        fonte: 'cnpj',
        agenteId: 90,
        usarQuando: 'Use quando vier o CNPJ da empresa.',
      });
      expect(vitrine.incluir).toHaveBeenCalledWith({
        fonte: 'cep',
        agenteId: 90,
        usarQuando: 'Use quando vier o CEP da obra.',
      });
      // A do "Também combina" que nunca entrou não vira "Agora não": o cartão "pode ganhar" segue oferecendo.
      expect(prontasApi.dispensar).not.toHaveBeenCalled();
      wrapper.unmount();
    });

    it('"Start" records as "Not now" only the tool the owner removed, not the "also fits" one that never came in', async () => {
      const wrapper = await noConfira();
      modeloDaConversa({
        ...MODELO,
        ferramentas: [MODELO.ferramentas[1]],
        tambem: [MODELO.ferramentas[0], ...MODELO.tambem],
        tiradas: ['cnpj'],
      });
      await flushPromises();

      await wrapper.get('[data-comecar] button').trigger('click');
      await flushPromises();

      expect(vitrine.incluir).toHaveBeenCalledTimes(1);
      expect(vitrine.incluir).toHaveBeenCalledWith(
        expect.objectContaining({ fonte: 'cep', agenteId: 90 })
      );
      expect(prontasApi.dispensar.mock.calls).toEqual([[90, 'cnpj']]);
      wrapper.unmount();
    });

    it('"Start" waits while a list of the line is still being saved', async () => {
      const wrapper = await noConfira();
      const original = store.dispatch.getMockImplementation();
      let responder;
      store.dispatch.mockImplementation((acao, dados) =>
        acao === 'autonomiaBuildThreads/mudarModeloPronto'
          ? new Promise(resolve => {
              responder = resolve;
            })
          : original(acao, dados)
      );
      const gaveta = await abrirLinha(wrapper, 'perguntas');
      gaveta.querySelector('[data-item="p1"] [data-tirar-item]').click();
      await flushPromises();
      gaveta.querySelector('[data-fechar]').click();
      await flushPromises();

      const comecar = () => wrapper.get('[data-comecar] button');
      expect(comecar().attributes('aria-busy')).toBe('true');
      await comecar().trigger('click');
      await flushPromises();
      expect(vitrine.incluir).not.toHaveBeenCalled();
      expect(rota.atual.query.etapa).not.toBe('comece');

      responder(null);
      await flushPromises();
      expect(comecar().attributes('aria-busy')).toBeUndefined();
      await comecar().trigger('click');
      await flushPromises();
      expect(vitrine.incluir).toHaveBeenCalledTimes(2);
      wrapper.unmount();
    });

    it('a reopened draft (only ?agente=, no conversation) reads the model from the agent and saves through the agent', async () => {
      prepararStore({ agente: { ...AGENTE, modelo_pronto: MODELO } });
      ligarConstrutor();
      const wrapper = await montar({ query: { agente: '90' } });

      expect(ordem).not.toContain('autonomiaBuildThreads/start');
      expect(wrapper.get('h1').text()).toBe(
        'AGENTS.JORNADA.RAMOS.CRIAR.TITULO'
      );
      expect(wrapper.find('[data-ja-vem]').exists()).toBe(false);
      expect(
        wrapper
          .get('[data-perguntas]')
          .findAll('button')
          .map(botao => botao.text())
      ).toEqual(MODELO.teste);

      const gaveta = await abrirLinha(wrapper, 'perguntas');
      gaveta.querySelector('[data-item="p2"] [data-tirar-item]').click();
      await flushPromises();

      expect(store.dispatch).toHaveBeenCalledWith(
        'autonomiaAgents/mudarModeloPronto',
        {
          agentId: 90,
          listas: {
            perguntas: [
              MODELO.perguntas[0],
              { ...MODELO.perguntas[1], tirada: true },
            ],
          },
        }
      );
      expect(ordem).not.toContain('autonomiaBuildThreads/mudarModeloPronto');
      wrapper.unmount();
    });

    it('a reopened draft also starts with the sentences of the line', async () => {
      prepararStore({ agente: { ...AGENTE, modelo_pronto: MODELO } });
      ligarConstrutor();
      const wrapper = await montar({ query: { agente: '90' } });

      await wrapper.get('[data-comecar] button').trigger('click');
      await flushPromises();

      expect(vitrine.incluir).toHaveBeenCalledWith({
        fonte: 'cnpj',
        agenteId: 90,
        usarQuando: 'Use quando vier o CNPJ da empresa.',
      });
      wrapper.unmount();
    });

    it('when the server opens the conversation without the model, the creation goes on as any sales agent', async () => {
      const wrapper = await montar({ query: { ramo: 'seguro_garantia' } });
      ligarConstrutor();
      modeloDaConversa(null);
      store.state['autonomiaBuildThreads/getThreadState'] = {
        ferramentas_sugeridas: ['cep'],
      };
      conversaFecha();
      await flushPromises();

      expect(wrapper.find('[data-pronto-do-ramo]').exists()).toBe(false);
      expect(wrapper.findAll('[data-ja-vem-item]')).toHaveLength(1);
      expect(wrapper.get('h1').text()).toBe('AGENTS.JORNADA.CRIAR.TITULO');
      wrapper.unmount();
    });

    it('an unknown key in ?ramo= is not a line of insurance: the Builder opens as always', async () => {
      const wrapper = await montar({ query: { ramo: 'seguro_de_vida' } });

      expect(store.dispatch).toHaveBeenCalledWith(
        'autonomiaBuildThreads/start',
        { type: 'custom', actuation: 'external', with_knowledge: true }
      );
      expect(wrapper.find('[data-ja-sabe]').exists()).toBe(false);
      wrapper.unmount();
    });
  });
});
