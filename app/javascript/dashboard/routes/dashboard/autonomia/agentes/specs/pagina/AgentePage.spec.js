import { nextTick, reactive } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import AgentePage from '../../pages/AgentePage.vue';
import { comNotaDaGaveta, semMensagens } from './i18nDaNota';
import { cenarioPrecisaDeVoce } from './cenarioPrecisaDeVoce';

// T07 · página do agente: estados (carregando, erro, não existe, parado, sem canal, escrito à mão,
// sem números, sem conversas), permissões, gavetas pelo :tab antigo, Parar/Voltar a atender,
// Excluir, Mudar conversando, cotação e interno.
const estado = vi.hoisted(() => ({
  podeGerenciar: true,
}));
const store = vi.hoisted(() => ({
  dispatch: vi.fn(),
  commit: vi.fn(),
  state: null,
  getters: {},
}));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return {
    useStore: () => store,
    useMapGetter: nome => computed(() => store.state?.[nome] ?? false),
  };
});
vi.mock('dashboard/composables/useCanManage', async () => {
  const { computed } = await import('vue');
  return {
    useCanManage: () => computed(() => estado.podeGerenciar),
    usePermissionGranted: () => computed(() => true),
  };
});
vi.mock('../../composables/usePermissoesDaJornada', async () => {
  const { computed } = await import('vue');
  return {
    usePermissoesDaJornada: () => ({
      podeConectarCanal: computed(() => estado.podeGerenciar),
      podeEscolherQuemRecebe: computed(() => true),
      podeAbrirAgendamento: computed(() => estado.podeGerenciar),
    }),
  };
});
const alerta = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', () => ({ useAlert: alerta }));
// #3211 — o acesso à seguradora do agente contratado: só o administrador grava o login e a senha.
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => true) }) };
});

const rota = vi.hoisted(() => ({ params: {} }));
const router = vi.hoisted(() => ({
  push: vi.fn(),
  replace: vi.fn(),
  resolve: vi.fn(destino => ({ href: `/app/${destino.name}` })),
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => router,
}));

const agentesApi = vi.hoisted(() => ({
  show: vi.fn(),
  analyticsConversations: vi.fn(),
  getTools: vi.fn(),
  getAjuda: vi.fn(),
  updateAjuda: vi.fn(),
}));
vi.mock('dashboard/api/autonomia/agents', () => ({ default: agentesApi }));
const jornadaApi = vi.hoisted(() => ({
  semana: vi.fn(),
  canaisOcupados: vi.fn(),
}));
vi.mock('dashboard/api/autonomia/jornada', () => ({ default: jornadaApi }));
const canaisApi = vi.hoisted(() => ({
  get: vi.fn(),
  connect: vi.fn(),
  disconnect: vi.fn(),
  ondeAtende: vi.fn(),
}));
vi.mock('dashboard/api/autonomia/channels', () => ({ default: canaisApi }));
const passagemApi = vi.hoisted(() => ({ ler: vi.fn(), escolher: vi.fn() }));
vi.mock('dashboard/api/autonomia/passagem', () => ({ default: passagemApi }));
const passagem = dados => ({
  pode_escolher: true,
  equipe: true,
  quem: null,
  pessoas: [
    { id: 4, name: 'Rita Lopes' },
    { id: 5, name: 'Ana Souza' },
  ],
  tambem: [],
  ...dados,
});
const faqApi = vi.hoisted(() => ({ list: vi.fn() }));
vi.mock('dashboard/api/autonomia/faqSuggestions', () => ({ default: faqApi }));
const paginasApi = vi.hoisted(() => ({ get: vi.fn() }));
vi.mock('dashboard/api/crmBookingPages', () => ({ default: paginasApi }));
// #1426 (4b) — conferências do material.
const materialApi = vi.hoisted(() => ({
  get: vi.fn(),
  resolver: vi.fn(),
}));
vi.mock('dashboard/api/autonomia/material', () => ({ default: materialApi }));
// #1429 F3 — a base de seguros do agente.
const baseApi = vi.hoisted(() => ({
  ler: vi.fn(),
  comparar: vi.fn(),
  atualizar: vi.fn(),
  desfazer: vi.fn(),
}));
vi.mock('dashboard/api/autonomia/baseDoAgente', () => ({ default: baseApi }));
// #3306 — os posts do agente que só responde comentários.
const postsApi = vi.hoisted(() => ({
  get: vi.fn(),
  list: vi.fn(),
  anuncios: vi.fn(),
}));
vi.mock('dashboard/api/agentesDoPost', () => ({ default: postsApi }));
vi.mock('dashboard/api/seusPosts', () => ({
  default: {
    get: vi.fn(() =>
      Promise.resolve({
        data: {
          perfis: [{ id: 'instagram-3', network: 'instagram', name: 'loja' }],
          perfil: {
            id: 'instagram-3',
            network: 'instagram',
            posts_status: 'ok',
            posts_recent: true,
            posts: [{ id: '1790', text: 'Seguro viagem.', image_url: null }],
          },
        },
      })
    ),
  },
}));

const no = seletor => document.querySelector(seletor);
const todos = seletor => [...document.querySelectorAll(seletor)];
const clicar = async seletor => {
  no(seletor).click();
  await flushPromises();
};

const bia = (extra = {}) => ({
  id: 7,
  name: 'Bia',
  status: 'active',
  enabled: true,
  mode: 'guided',
  agent_type: 'support',
  actuation: 'external',
  channels_count: 1,
  has_instruction: true,
  config: { response_window: 'always' },
  ...extra,
});

const L2 = [
  {
    inbox_id: 1,
    name: 'WhatsApp do Centro',
    occupied_by: { kind: 'agent', agent_id: 7, agent_name: 'Bia' },
  },
  { inbox_id: 2, name: 'Instagram', occupied_by: null },
];

const preparar = ({
  agente = bia(),
  show = null,
  semana = { answered: 12, handed: 3, resolved: 5 },
  canais = L2,
  perguntas = [],
  caixas = [{ id: 1, working_hours_enabled: false }],
} = {}) => {
  store.state = reactive({
    'accounts/isFeatureEnabledonAccount': () => false,
    records: [],
    'autonomiaSources/getKnowledgeSources': [],
    'autonomiaSources/getUIFlags': { fetchingList: false },
    'inboxes/getInboxes': caixas,
    'autonomiaBuildThreads/getMessages': [],
    'autonomiaBuildThreads/getUIFlags': {},
  });
  store.getters = {
    'autonomiaAgents/getRecord': id =>
      store.state.records.find(item => item.id === Number(id)) || {},
  };
  store.dispatch.mockImplementation(async (acao, dados) => {
    if (acao === 'autonomiaAgents/upsert') store.state.records = [dados];
    if (acao === 'autonomiaAgents/update') {
      store.state.records = [{ ...store.state.records[0], ...dados }];
    }
    return null;
  });
  agentesApi.show.mockImplementation(show || (async () => ({ data: agente })));
  jornadaApi.semana.mockImplementation(async () => {
    if (!semana) throw new Error('404');
    return { data: { payload: [{ agent_id: 7, ...semana }] } };
  });
  jornadaApi.canaisOcupados.mockResolvedValue({ data: { payload: canais } });
  faqApi.list.mockResolvedValue({ data: { payload: perguntas } });
};

const montar = async (props = {}) => {
  const wrapper = mount(AgentePage, {
    attachTo: document.body,
    props: { agentId: '7', ...props },
  });
  await flushPromises();
  return wrapper;
};

const texto = () => document.body.textContent;

describe('AgentePage', () => {
  beforeAll(() => {
    HTMLDialogElement.prototype.showModal = vi.fn(function abrir() {
      this.setAttribute('open', '');
    });
    HTMLDialogElement.prototype.close = vi.fn(function fechar() {
      this.removeAttribute('open');
    });
  });

  beforeEach(() => {
    estado.podeGerenciar = true;
    passagemApi.ler.mockResolvedValue({ data: { passa: null } });
    rota.params = { agentId: '7' };
    store.dispatch.mockReset();
    store.commit.mockReset();
    agentesApi.getTools.mockReset();
    router.push.mockReset();
    router.replace.mockReset();
    alerta.mockReset();
    materialApi.get.mockReset();
    materialApi.get.mockResolvedValue({
      data: { problemas: [] },
    });
    preparar();
  });

  afterEach(() => {
    document.body.innerHTML = '';
  });

  describe('#4011 · a linha Stories do Instagram', () => {
    const abrirPagina = async ({
      tipo,
      instagram = '17841400000000000',
      ligada = true,
      agente = bia(),
    }) => {
      preparar({
        agente,
        caixas: [{ id: 1, channel_type: tipo, instagram_id: instagram }],
      });
      store.state.getCurrentAccountId = 1;
      store.state['accounts/getAccount'] = () => ({
        features: { contato_relacao: true },
      });
      store.state['accounts/isFeatureEnabledonAccount'] = (_id, chave) =>
        chave === 'contato_relacao' || ligada;
      return montar();
    };

    it.each([
      ['conectada pelo Instagram', 'Channel::Instagram'],
      ['conectada pela página do Facebook', 'Channel::FacebookPage'],
    ])('aparece com uma caixa do Instagram %s', async (_caso, tipo) => {
      const wrapper = await abrirPagina({ tipo });
      expect(no('[data-linha="stories"]')).not.toBeNull();
      wrapper.unmount();
    });

    it.each([
      ['outra caixa', { tipo: 'Channel::Whatsapp', instagram: null }],
      [
        'página do Facebook sem Instagram',
        { tipo: 'Channel::FacebookPage', instagram: null },
      ],
      ['conta sem a chave', { tipo: 'Channel::Instagram', ligada: false }],
      [
        'agente interno',
        {
          tipo: 'Channel::Instagram',
          agente: bia({ actuation: 'internal' }),
        },
      ],
      [
        'a Lia',
        {
          tipo: 'Channel::Instagram',
          agente: bia({ agent_type: 'insurance_quote' }),
        },
      ],
    ])('não aparece: %s', async (_caso, cenario) => {
      const wrapper = await abrirPagina(cenario);
      expect(no('[data-bloco="resumo"]')).not.toBeNull();
      expect(no('[data-linha="stories"]')).toBeNull();
      wrapper.unmount();
    });
  });

  describe('#4010 · a linha O que ele vende', () => {
    it.each([
      ['com a chave da venda', true],
      ['sem a chave', false],
    ])('%s: aparece %s', async (_caso, ligada) => {
      preparar({ agente: bia() });
      store.state.getCurrentAccountId = 1;
      store.state['accounts/isFeatureEnabledonAccount'] = (_id, chave) =>
        ligada && chave === 'meta_ads_venda_na_conversa';
      const wrapper = await montar();
      expect(wrapper.findComponent({ name: 'LinhaVende' }).exists()).toBe(
        ligada
      );
      wrapper.unmount();
    });
  });

  describe('#3306 · o agente que só responde comentários', () => {
    const SO = 'AGENTS.AGENTE_DO_POST.SO_COMENTARIOS';
    const bruno = (extra = {}) =>
      bia({
        name: 'Bruno',
        mode: 'manual',
        channels_count: 0,
        instruction: 'Atendemos Campinas.',
        so_comentarios: true,
        tem_onde_trabalhar: true,
        cuida: [{ id: 70, kind: 'post' }],
        ...extra,
      });
    const abrirPagina = async agente => {
      preparar({ agente });
      store.state['accounts/isFeatureEnabledonAccount'] = () => true;
      return montar();
    };

    beforeEach(() => {
      postsApi.list.mockResolvedValue({ data: { cuidados: [] } });
      postsApi.get.mockResolvedValue({
        data: { id: 70, legenda: 'Cozinha nova.', capa: null, status: 'on' },
      });
    });

    it('mostra os posts e o que ele sabe, sem nada de canal nem dos números da semana', async () => {
      const wrapper = await abrirPagina(bruno());

      expect(no('[data-post="70"]').textContent).toContain('Cozinha nova.');
      expect(no('[data-linha="sabe"]').textContent).toContain(
        'Atendemos Campinas.'
      );
      expect(no('[role="switch"]').ariaChecked).toBe('true');
      expect(no('[data-semana]')).toBeNull();
      expect(no('[data-acao-principal]')).toBeNull();
      await clicar('[data-post="70"]');
      expect(router.push).toHaveBeenCalledWith({
        name: 'autonomia_post_comments',
        params: { careId: 70 },
      });
      wrapper.unmount();
    });

    it('parar fala dos comentários, e ligar não pede canal', async () => {
      const wrapper = await abrirPagina(bruno());

      await clicar('[role="switch"]');
      expect(texto()).toContain(`${SO}.INTERRUPTOR.PARAR_TEXTO`);
      wrapper.unmount();

      const parado = await abrirPagina(bruno({ status: 'paused' }));
      expect(no('[data-parado]').textContent).toContain(`${SO}.PAGINA.PARADO`);
      await clicar('[role="switch"]');
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
        id: 7,
        enabled: true,
        status: 'active',
      });
      expect(alerta).toHaveBeenCalledWith(`${SO}.INTERRUPTOR.VOLTOU`);
      parado.unmount();
    });

    it('com todos os posts pausados, ligar diz para abrir um deles', async () => {
      const wrapper = await abrirPagina(bruno({ tem_onde_trabalhar: false }));

      await clicar('[role="switch"]');
      expect(alerta).toHaveBeenCalledWith(`${SO}.PAGINA.POSTS_PAUSADOS`);
      expect(store.dispatch).not.toHaveBeenCalledWith(
        'autonomiaAgents/update',
        expect.anything()
      );
      wrapper.unmount();
    });

    it('parado e sem post, ligar pergunta qual post; escolhido, liga e abre o cuidado com ele', async () => {
      const wrapper = await abrirPagina(
        bruno({ status: 'paused', tem_onde_trabalhar: false, cuida: [] })
      );

      await clicar('[role="switch"]');
      await clicar('[data-criar-post="1790"]');
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
        id: 7,
        enabled: true,
        status: 'active',
      });
      expect(router.push).toHaveBeenLastCalledWith({
        name: 'seus_posts_cuidar',
        params: { postId: '1790' },
        query: {
          perfil: 'instagram-3',
          de: 'agentes',
          modos: 'comment',
          agente: 7,
        },
      });
      wrapper.unmount();
    });

    it('o arquivo que ele não conseguiu usar não aparece como sabido, na página nem ao mudar', async () => {
      preparar({ agente: bruno() });
      store.state['accounts/isFeatureEnabledonAccount'] = () => true;
      store.state['autonomiaSources/getKnowledgeSources'] = [
        { id: 1, reference: 'tabela.pdf', status: 'ready' },
        { id: 2, reference: 'imagem.pdf', status: 'failed' },
      ];
      const wrapper = await montar();

      const ruins = () =>
        [...document.body.querySelectorAll('[data-arquivo-ruim]')].map(aviso =>
          aviso.parentElement.textContent.includes('imagem.pdf')
        );
      expect(ruins()).toEqual([true]);
      await clicar('[data-mudar-sabe]');
      expect(ruins()).toEqual([true, true]);
      wrapper.unmount();
    });

    it('mudar o que ele sabe só grava no "Salvar", e manda só o que mudou', async () => {
      const wrapper = await abrirPagina(bruno());

      await clicar('[data-mudar-sabe]');
      const campo = no('[data-mudar-texto]');
      campo.value = 'Atendemos Campinas e Valinhos.';
      campo.dispatchEvent(new Event('input'));
      const tabela = new File(['x'], 'tabela.pdf');
      const arquivos = no('[data-arquivo-campo]');
      Object.defineProperty(arquivos, 'files', { value: [tabela] });
      arquivos.dispatchEvent(new Event('change'));
      await nextTick();
      expect(store.dispatch).not.toHaveBeenCalledWith(
        'autonomiaAgents/update',
        expect.anything()
      );

      await clicar('[data-salvar]');
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
        id: 7,
        mode: 'manual',
        instruction: 'Atendemos Campinas e Valinhos.',
      });
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/create', {
        agentId: 7,
        descriptor: { file: tabela, kind: 'knowledge' },
      });
      expect(no('[data-mudar-texto]')).toBeNull();
      wrapper.unmount();
    });

    it('quem só vê não muda nada', async () => {
      estado.podeGerenciar = false;
      const wrapper = await abrirPagina(bruno());

      expect(no('[role="switch"]')).toBeNull();
      expect(no('[data-mudar-sabe]')).toBeNull();
      expect(no('[data-escolher-post]')).toBeNull();
      wrapper.unmount();
    });
  });

  describe('estados de carga', () => {
    it('shows the skeleton while loading (t07-carregando)', async () => {
      preparar({ show: () => new Promise(() => {}) });
      const wrapper = await montar();
      expect(no('[role="status"]').textContent).toContain('PAGINA.CARREGANDO');
      expect(no('[data-esqueleto]')).not.toBeNull();
      expect(no('[data-heroi]')).toBeNull();
      wrapper.unmount();
    });

    it('says the agent no longer exists and goes back to the list (t07-naoexiste)', async () => {
      preparar({
        show: async () => {
          throw Object.assign(new Error('404'), { response: { status: 404 } });
        },
      });
      const wrapper = await montar();
      expect(no('[data-nao-existe]').textContent).toContain(
        'PAGINA.NAO_EXISTE'
      );
      await clicar('[data-nao-existe] button');
      expect(router.push).toHaveBeenCalledWith({
        name: 'autonomia_agents_index',
      });
      wrapper.unmount();
    });

    it('shows the standard error and tries again (t07-erro)', async () => {
      let falhar = true;
      preparar({
        show: async () => {
          if (falhar)
            throw Object.assign(new Error('500'), {
              response: { status: 500 },
            });
          return { data: bia() };
        },
      });
      const wrapper = await montar();
      expect(no('[data-erro-abrir]').textContent).toContain(
        'PAGINA.ERRO_ABRIR_GARANTIA'
      );
      falhar = false;
      await clicar('[data-erro-abrir] button');
      expect(no('[data-heroi]')).not.toBeNull();
      wrapper.unmount();
    });
  });

  describe('T07 · atendendo', () => {
    it('has a single navy hero with the name, where it answers and the switch on', async () => {
      const wrapper = await montar();
      expect(todos('[data-heroi]')).toHaveLength(1);
      expect(no('h1').textContent.trim()).toBe('Bia');
      expect(no('[data-heroi] [data-onde]').textContent).toContain(
        'PAGINA.RESPONDE_NO'
      );
      const interruptor = no('[role="switch"]');
      expect(interruptor.getAttribute('aria-checked')).toBe('true');
      expect(interruptor.className).toContain('min-h-11');
      expect(no('[data-acao-principal]').textContent).toContain('PAGINA.MUDAR');
      expect(no('[data-mais]')).not.toBeNull();
      expect(no('[data-faixa-parado]')).toBeNull();
      wrapper.unmount();
    });

    it('lets the More options menu out of the hero: only the rings are clipped', async () => {
      const wrapper = await montar();
      const heroi = no('[data-heroi]');
      expect(heroi.className).not.toContain('overflow-hidden');
      expect(heroi.className).not.toContain('overflow-clip');
      // overflow-clip (não hidden): recorta os anéis sem virar contêiner de rolagem.
      expect(
        heroi.querySelector('span[aria-hidden="true"]').className
      ).toContain('overflow-clip');
      await clicar('[data-mais]');
      expect(todos('[role="menuitem"]').map(i => i.dataset.item)).toEqual([
        'foto',
        'versoes',
        'instrucoes',
        'excluir',
      ]);
      wrapper.unmount();
    });

    it('keeps icon and text side by side on narrow screens', async () => {
      const wrapper = await montar();
      ['sabe', 'onde', 'jeito'].forEach(linha => {
        const coluna = no(`[data-linha="${linha}"] h3`).parentElement;
        expect(coluna.className).toContain('min-w-0');
        expect(coluna.className).toContain('flex-1');
        expect(coluna.parentElement.className).not.toContain('flex-wrap');
      });
      wrapper.unmount();
    });

    it('reads the week numbers for this agent only, with no percentage', async () => {
      const wrapper = await montar();
      expect(jornadaApi.semana).toHaveBeenCalledWith({ agentId: 7 });
      expect(todos('[data-numero]').map(n => n.textContent)).toEqual([
        expect.stringContaining('12'),
        expect.stringContaining('3'),
        expect.stringContaining('5'),
      ]);
      expect(texto()).not.toContain('%');
      wrapper.unmount();
    });

    it('has no native select and none of the forbidden words', async () => {
      const wrapper = await montar();
      expect(no('select')).toBeNull();
      ['Ligar', 'confiança', 'certeza', 'Primeira mensagem'].forEach(palavra =>
        expect(texto()).not.toContain(palavra)
      );
      wrapper.unmount();
    });

    // #4229 — a página só diz que passa quando a conversa chega a alguém; senão, convida a escolher quem recebe.
    it('says who receives and changes it right there', async () => {
      passagemApi.ler.mockResolvedValue({ data: passagem({ passa: true }) });
      const wrapper = await montar();
      expect(no('[data-convite-quem-recebe]')).toBeNull();
      expect(no('[data-linha="passa"]').textContent).toContain(
        'AGENTS.JORNADA.PASSAGEM.EQUIPE'
      );
      await clicar('[data-alterar="quem-recebe"]');
      todos('[role="dialog"] [role="radio"]')[2].click();
      passagemApi.escolher.mockResolvedValue({
        data: passagem({ passa: true, quem: { id: 5, name: 'Ana Souza' } }),
      });
      await clicar('[role="dialog"] [data-salvar]');
      expect(passagemApi.escolher).toHaveBeenCalledWith('7', 5);
      expect(no('[data-quem-recebe]').textContent.trim()).toBe('Ana Souza');
      expect(document.activeElement.id).toBe('quem-recebe-titulo');
      wrapper.unmount();
    });

    it('invites to choose when no one receives, and does not claim it hands off', async () => {
      passagemApi.ler.mockResolvedValue({ data: passagem({ passa: false }) });
      const wrapper = await montar();
      expect(no('[data-linha="passa"]')).toBeNull();
      await clicar('[data-escolher-quem-recebe]');
      expect(no('[role="dialog"] [data-salvar]')).not.toBeNull();
      wrapper.unmount();

      passagemApi.ler.mockResolvedValue({
        data: { passa: false, pode_escolher: false },
      });
      const sem = await montar();
      expect(no('[data-convite-quem-recebe]')).not.toBeNull();
      expect(no('[data-escolher-quem-recebe]')).toBeNull();
      sem.unmount();
    });

    it('names the channel where no one is notified when the others already hand off', async () => {
      passagemApi.ler.mockResolvedValue({
        data: passagem({ passa: false, sem_aviso: ['Site'] }),
      });
      const wrapper = await montar();
      expect(no('[data-convite-quem-recebe]').textContent).toContain(
        'CONVITE.TEXTO_PARCIAL'
      );
      wrapper.unmount();
    });

    it('says nothing when the reading fails', async () => {
      passagemApi.ler.mockRejectedValue(new Error('500'));
      const wrapper = await montar();
      expect(no('[data-linha="passa"]')).toBeNull();
      expect(no('[data-convite-quem-recebe]')).toBeNull();
      wrapper.unmount();
    });

    it('asks before stopping and saves only the status (T15)', async () => {
      const wrapper = await montar();
      await clicar('[role="switch"]');
      expect(no('dialog[open]').textContent).toContain('PAGINA.PARAR.TITULO');
      await clicar('dialog[open] [data-confirmar]');
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
        id: 7,
        status: 'paused',
      });
      expect(alerta).toHaveBeenCalledWith('AGENTS.JORNADA.PAGINA.PARAR.FEITO');
      expect(no('[data-faixa-parado]')).not.toBeNull();
      wrapper.unmount();
    });

    it('sends the question from the Testar block to the test drawer', async () => {
      store.dispatch.mockImplementation(async (acao, dados) => {
        if (acao === 'autonomiaAgents/upsert') store.state.records = [dados];
        if (acao === 'autonomiaAgents/test') return { reply: 'Abrimos sim.' };
        return null;
      });
      const wrapper = await montar();
      const campo = no('[data-pergunta]');
      campo.value = 'Vocês abrem no sábado?';
      campo.dispatchEvent(new Event('input'));
      await clicar('[data-perguntar]');
      expect(store.dispatch).toHaveBeenCalledWith(
        'autonomiaAgents/test',
        expect.objectContaining({ message: 'Vocês abrem no sábado?' })
      );
      expect(no('[role="dialog"]').textContent).toContain(
        'PAGINA.TESTE.TITULO'
      );
      wrapper.unmount();
    });

    it('swaps the page for Mudar conversando and comes back', async () => {
      const wrapper = await montar();
      await clicar('[data-acao-principal]');
      expect(no('[data-heroi]')).toBeNull();
      expect(no('[data-abertura]')).not.toBeNull();
      await clicar('[data-pronto]');
      expect(no('[data-heroi]')).not.toBeNull();
      wrapper.unmount();
    });

    it('deletes after confirming and goes back to the list (T16)', async () => {
      const wrapper = await montar();
      await clicar('[data-mais]');
      await clicar('[data-item="excluir"]');
      expect(no('dialog[open]').textContent).toContain('PAGINA.EXCLUIR.EXTRA');
      await clicar('dialog[open] [data-confirmar]');
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/delete', 7);
      expect(router.push).toHaveBeenCalledWith({
        name: 'autonomia_agents_index',
      });
      expect(alerta).toHaveBeenCalledWith(
        'AGENTS.JORNADA.PAGINA.EXCLUIR.FEITO'
      );
      wrapper.unmount();
    });

    it('keeps a calm screen while deleting, never the open error (T16)', async () => {
      const wrapper = await montar();
      const anterior = store.dispatch.getMockImplementation();
      store.dispatch.mockImplementation(async (acao, dados) => {
        if (acao === 'autonomiaAgents/delete') store.state.records = [];
        return anterior(acao, dados);
      });
      await clicar('[data-mais]');
      await clicar('[data-item="excluir"]');
      await clicar('dialog[open] [data-confirmar]');
      expect(no('[data-erro-abrir]')).toBeNull();
      expect(router.push).toHaveBeenCalledWith({
        name: 'autonomia_agents_index',
      });
      wrapper.unmount();
    });

    it('offers "Stop answering" from the delete dialog when the agent is answering', async () => {
      const wrapper = await montar();
      await clicar('[data-mais]');
      await clicar('[data-item="excluir"]');
      await clicar('dialog[open] [data-atalho-parar]');
      const abertos = todos('dialog[open]');
      expect(abertos).toHaveLength(1);
      expect(abertos[0].textContent).toContain('PARAR.TITULO');
      wrapper.unmount();
    });

    it('drops the old tab from the URL when going to Mudar conversando', async () => {
      rota.params = { agentId: '7', tab: 'test' };
      const wrapper = await montar({ gaveta: 'testar' });
      router.replace.mockClear();
      await clicar('[data-acao-principal]');
      expect(router.replace).toHaveBeenCalledWith({
        name: 'autonomia_agent_panel',
        params: { agentId: '7' },
      });
      rota.params = {};
      wrapper.unmount();
    });

    it('keeps the file count steady while the files are read again', async () => {
      const wrapper = await montar();
      store.state['autonomiaSources/getKnowledgeSources'] = [
        { id: 1, status: 'processing' },
        { id: 2, status: 'ready' },
      ];
      await flushPromises();
      const linha = () => no('[data-linha="sabe"]').textContent;
      expect(linha()).toContain('BLOCO_SABE.N_FONTES');

      store.state['autonomiaSources/getUIFlags'] = { fetchingList: true };
      store.state['autonomiaSources/getKnowledgeSources'] = [];
      await flushPromises();
      expect(linha()).toContain('BLOCO_SABE.N_FONTES');
      expect(linha()).not.toContain('SO_CONVERSA');
      wrapper.unmount();
    });

    it('warns before writing the instructions by hand (T14)', async () => {
      const wrapper = await montar();
      await clicar('[data-mais]');
      await clicar('[data-item="instrucoes"]');
      expect(no('dialog[open]').textContent).toContain(
        'INSTRUCOES.AVISO_TITULO'
      );
      expect(no('dialog[open] [data-aviso]').textContent).toContain(
        'INSTRUCOES.AVISO_TEXTO'
      );
      expect(no('[data-instrucao]')).toBeNull();
      await clicar('dialog[open] [data-confirmar]');
      expect(no('[data-instrucao]')).not.toBeNull();
      expect(store.dispatch).not.toHaveBeenCalledWith(
        'autonomiaAgents/update',
        expect.anything()
      );
      wrapper.unmount();
    });
  });

  describe('variantes', () => {
    it('stopped: amber band, switch off, turning on goes through the channel confirmation (t07-parado)', async () => {
      preparar({ agente: bia({ status: 'paused' }) });
      const wrapper = await montar();
      expect(no('[data-faixa-parado]').textContent).toContain(
        'PAGINA.PARADO_FAIXA'
      );
      expect(no('[role="switch"]').getAttribute('aria-checked')).toBe('false');
      expect(no('[data-heroi] [data-onde]').textContent).toContain(
        'PAGINA.PARADO_NO'
      );

      await clicar('[role="switch"]');
      expect(no('[role="dialog"]').textContent).toContain('ONDE_QUANDO.TITULO');
      expect(no('[role="dialog"] [data-confirmar]').textContent).toContain(
        'PAGINA.ONDE.VOLTAR'
      );
      expect(store.dispatch).not.toHaveBeenCalledWith(
        'autonomiaAgents/update',
        expect.anything()
      );
      wrapper.unmount();
    });

    // #1366 — ativo e ligado no servidor, sem canal (a Livia da conta 17): Parado, nunca Atendendo.
    it('active with no channel: stopped, "not on any channel", and the switch goes to the channel choice', async () => {
      preparar({
        agente: bia({ channels_count: 0, tem_onde_trabalhar: false }),
        canais: [{ inbox_id: 2, name: 'Instagram', occupied_by: null }],
      });
      const wrapper = await montar();
      expect(no('[role="switch"]').getAttribute('aria-checked')).toBe('false');
      expect(no('[data-heroi] [data-onde]').textContent).toContain(
        'PAGINA.NENHUM_CANAL'
      );
      expect(texto()).not.toContain('PAGINA.RESPONDE_NO');

      await clicar('[role="switch"]');
      expect(no('[role="dialog"]').textContent).toContain('ONDE_QUANDO.TITULO');
      expect(no('[role="dialog"] [data-confirmar]').textContent).toContain(
        'PAGINA.ONDE.COMECAR'
      );
      expect(store.dispatch).not.toHaveBeenCalledWith(
        'autonomiaAgents/update',
        expect.anything()
      );
      wrapper.unmount();
    });

    it('reads the agent again after leaving the last channel (the server stopped it)', async () => {
      canaisApi.disconnect.mockResolvedValue({});
      const wrapper = await montar();
      await clicar('[data-alterar="onde"]');
      await clicar('[data-nao-atender]');
      await clicar('dialog[open] [data-botoes] [data-confirmar]');

      expect(canaisApi.disconnect).toHaveBeenCalledWith(7, 1);
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/show', 7);
      wrapper.unmount();
    });

    it('active with no channel: a view only seat reads "Parado" in the pill', async () => {
      estado.podeGerenciar = false;
      preparar({
        agente: bia({ channels_count: 0, tem_onde_trabalhar: false }),
      });
      const wrapper = await montar();
      expect(no('[data-heroi]').textContent).toContain(
        'AGENTS.JORNADA.STATUS.PARADO'
      );
      expect(no('[data-heroi]').textContent).not.toContain(
        'AGENTS.JORNADA.STATUS.ATENDENDO'
      );
      wrapper.unmount();
    });

    it('no channel: says so and offers to choose one (t07-semcanal)', async () => {
      preparar({
        agente: bia({ status: 'paused', channels_count: 0 }),
        canais: [{ inbox_id: 2, name: 'Instagram', occupied_by: null }],
      });
      const wrapper = await montar();
      expect(no('[data-heroi] [data-onde]').textContent).toContain(
        'PAGINA.NENHUM_CANAL'
      );
      await clicar('[data-escolher-canal]');
      expect(no('[role="dialog"] [data-confirmar]').textContent).toContain(
        'PAGINA.ONDE.COMECAR'
      );
      wrapper.unmount();
    });

    it('written by hand: Edit instructions instead of Mudar conversando (t07-manual)', async () => {
      preparar({ agente: bia({ mode: 'manual', instruction: 'Atenda.' }) });
      const wrapper = await montar();
      expect(no('[data-acao-principal]').textContent).toContain(
        'PAGINA.EDITAR_INSTRUCOES'
      );
      expect(no('[data-alterar="jeito"]')).toBeNull();
      await clicar('[data-acao-principal]');
      expect(no('[data-instrucao]').value).toBe('Atenda.');
      wrapper.unmount();
    });

    it('hides the numbers when L1 fails (t07-semnumeros)', async () => {
      preparar({ semana: null });
      const wrapper = await montar();
      expect(no('[data-semana]')).toBeNull();
      expect(no('[data-semana-vazia]')).toBeNull();
      wrapper.unmount();
    });

    it('says the numbers come later when there is nothing this week (t07-semconversas)', async () => {
      preparar({ semana: { answered: 0, handed: 0 } });
      const wrapper = await montar();
      expect(no('[data-semana-vazia]')).not.toBeNull();
      wrapper.unmount();
    });

    it('opens the conversations of the week from the numbers (t07-conversas)', async () => {
      agentesApi.analyticsConversations.mockResolvedValue({
        data: { payload: [] },
      });
      const wrapper = await montar();
      await clicar('[data-numero="passadas"]');
      expect(agentesApi.analyticsConversations).toHaveBeenCalledWith(7, {
        range: '7d',
        metric: 'passadas',
      });
      wrapper.unmount();
    });

    it('counts the customer questions to check', async () => {
      preparar({ perguntas: [{ id: 1 }, { id: 2 }] });
      const wrapper = await montar();
      expect(no('[data-perguntas-para-conferir]').textContent).toContain(
        'BLOCO_SABE.N_PERGUNTAS'
      );
      wrapper.unmount();
    });

    // #1426 — na Fase 2 o quadro avisa quantos materiais precisam do dono (reprovados ou não lidos), sem o cartão.
    describe('material that needs the owner', () => {
      const MATERIAL = [
        {
          id: 1,
          status: 'ready',
          review: { status: 'needs_resend', reviewed_at: '2026-10-19' },
        },
        { id: 2, status: 'failed' },
        {
          id: 3,
          status: 'ready',
          review: { status: 'needs_review', reviewed_at: null },
        },
        {
          id: 4,
          status: 'ready',
          review: { status: 'accepted', reviewed_at: '2026-10-19' },
        },
      ];
      const comMaterial = async ligada => {
        store.state.getCurrentAccountId = 1;
        store.state['accounts/getAccount'] = () => ({
          autonomia_agents_fase2: ligada,
        });
        const wrapper = await montar();
        store.state['autonomiaSources/getKnowledgeSources'] = MATERIAL;
        await flushPromises();
        return wrapper;
      };

      it('counts them with the Fase 2', async () => {
        const wrapper = await comMaterial(true);
        const aviso = no('[data-problemas-no-material]');
        expect(aviso.textContent).toContain('BLOCO_SABE.N_PROBLEMAS');
        expect(
          wrapper
            .findComponent({ name: 'PaginaBlocos' })
            .props('problemasNoMaterial')
        ).toBe(2);
        wrapper.unmount();
      });

      it('says nothing without the Fase 2', async () => {
        const wrapper = await comMaterial(false);
        expect(no('[data-problemas-no-material]')).toBeNull();
        wrapper.unmount();
      });

      // #1426 (4b) — os cartões do "um problema por vez" também contam, sem contar duas vezes o mesmo material.
      it('adds the cards of the checks, once per material', async () => {
        materialApi.get.mockResolvedValue({
          data: {
            problemas: [
              { id: 'contradicao-a', tipo: 'contradicao', fontes: [4, 1] },
              { id: 'duplicado-8-9', tipo: 'duplicado', fontes: [8, 9] },
            ],
          },
        });
        const wrapper = await comMaterial(true);
        await flushPromises();

        expect(materialApi.get).toHaveBeenCalledWith(7);
        // 2 cartões + o material 2 (não deu para ler, sem cartão); o 1 já está no cartão da contradição
        expect(
          wrapper
            .findComponent({ name: 'PaginaBlocos' })
            .props('problemasNoMaterial')
        ).toBe(3);
        wrapper.unmount();
      });

      // #3543 — o site cuja página não abriu de novo tem o cartão montado na tela (utils/siteLido.js): o quadro conta
      // igual à gaveta.
      it('counts the card of a site page that did not open again, like the drawer', async () => {
        materialApi.get.mockResolvedValue({ data: { problemas: [] } });
        store.state.getCurrentAccountId = 1;
        store.state['accounts/getAccount'] = () => ({
          autonomia_agents_fase2: true,
        });
        const wrapper = await montar();
        store.state['autonomiaSources/getKnowledgeSources'] = [
          {
            id: 5,
            source_type: 'link',
            reference: 'https://loja.com.br',
            status: 'ready',
            review: { status: 'accepted', reviewed_at: '2026-12-10' },
            metadata: {
              site: {
                lidas: [{ titulo: 'Loja', url: 'https://loja.com.br/' }],
                caiu: [{ titulo: '', url: 'https://loja.com.br/precos' }],
                desistiu: true,
              },
            },
          },
        ];
        await flushPromises();
        expect(
          wrapper
            .findComponent({ name: 'PaginaBlocos' })
            .props('problemasNoMaterial')
        ).toBe(1);
        wrapper.unmount();
      });

      // #3672 — o mesmo cenário do PrecisaDeVoce.spec.js: o quadro diz o N que a gaveta percorre ("1 de N"). O site que
      // não deixa ler conta; o que o sistema ainda vai tentar e as páginas sem o que ler (#3665) não.
      it('counts the same queue the drawer walks', async () => {
        const { fontes, problemas, esperados } = cenarioPrecisaDeVoce(
          Date.now()
        );
        materialApi.get.mockResolvedValue({ data: { problemas } });
        store.state.getCurrentAccountId = 1;
        store.state['accounts/getAccount'] = () => ({
          autonomia_agents_fase2: true,
        });
        const wrapper = await montar();
        store.state['autonomiaSources/getKnowledgeSources'] = fontes;
        await flushPromises();
        expect(
          wrapper
            .findComponent({ name: 'PaginaBlocos' })
            .props('problemasNoMaterial')
        ).toBe(esperados.length);
        // #3675 — a gaveta recebe a fila que a página contou, no mesmo relógio: os dois números não divergem.
        wrapper
          .findComponent({ name: 'PaginaBlocos' })
          .vm.$emit('abrir', 'sabe');
        await flushPromises();
        const gaveta = wrapper.findComponent({ name: 'GavetaOQueSabe' });
        expect(gaveta.props('fila').map(item => item.id)).toEqual(esperados);
        // "Ler as que faltaram" num site: a página o tira da fila na hora, e o quadro acompanha.
        gaveta.vm.$emit('continuou', 5);
        await flushPromises();
        expect(
          wrapper
            .findComponent({ name: 'PaginaBlocos' })
            .props('problemasNoMaterial')
        ).toBe(gaveta.props('fila').length);
        wrapper.unmount();
      });

      it('does not read the checks without the Fase 2', async () => {
        const wrapper = await comMaterial(false);
        expect(materialApi.get).not.toHaveBeenCalled();
        wrapper.unmount();
      });
    });
  });

  // #2976 — as listas do agente pronto por ramo que já atende: o bloco só para o agente que as traz, e quem só vê
  // abre a gaveta sem botão nenhum.
  describe('listas do ramo', () => {
    const doRamo = () =>
      bia({
        listas_do_ramo: {
          perguntas: [{ id: 'p1', texto: 'Qual o CNPJ?', tirada: false }],
          documentos: [],
        },
      });

    it('has no block for an agent that was not born from a ready-made agent', async () => {
      const wrapper = await montar();
      expect(no('[data-pronto-do-ramo]')).toBeNull();
      wrapper.unmount();
    });

    it('lets who manages change the lists of the agent that brings them', async () => {
      preparar({ agente: doRamo() });
      const wrapper = await montar();

      await clicar('[data-pronto-do-ramo] [data-linha="perguntas"] button');

      expect(no('[role="dialog"] [data-tirar-item]')).not.toBeNull();
      wrapper.unmount();
    });

    it('opens the lists read-only for who can only see', async () => {
      estado.podeGerenciar = false;
      preparar({ agente: doRamo() });
      const wrapper = await montar();

      await clicar('[data-pronto-do-ramo] [data-linha="perguntas"] button');

      expect(no('[role="dialog"] [data-item="p1"]')).not.toBeNull();
      expect(no('[role="dialog"] [data-tirar-item]')).toBeNull();
      wrapper.unmount();
    });
  });

  describe('só ver', () => {
    beforeEach(() => {
      estado.podeGerenciar = false;
    });

    it('reads and tests, with no writing action at all', async () => {
      const wrapper = await montar();
      expect(no('[role="switch"]')).toBeNull();
      expect(no('[data-acao-principal]')).toBeNull();
      expect(no('[data-faixa-so-ver]').textContent).toContain('PAGINA.SO_VER');
      expect(no('[data-heroi]').textContent).toContain('STATUS.ATENDENDO');
      expect(no('[data-bloco="testar"]')).not.toBeNull();
      expect(no('[data-alterar="sabe"]').textContent).toContain('PAGINA.VER');
      expect(no('[data-alterar="onde"]')).toBeNull();
      expect(no('[data-alterar="jeito"]')).toBeNull();
      expect(no('[data-numero]').tagName).toBe('DIV');
      expect(faqApi.list).not.toHaveBeenCalled();

      await clicar('[data-mais]');
      expect(todos('[role="menuitem"]').map(i => i.dataset.item)).toEqual([
        'versoes',
      ]);
      wrapper.unmount();
    });

    it('ignores an old tab that would write', async () => {
      rota.params = { agentId: '7', tab: 'channels' };
      const wrapper = await montar({ gaveta: 'onde' });
      expect(no('[role="dialog"]')).toBeNull();
      wrapper.unmount();
    });
  });

  describe('gaveta pelo :tab antigo', () => {
    it('opens What it knows and drops the tab from the URL when closing', async () => {
      rota.params = { agentId: '7', tab: 'knowledge' };
      const wrapper = await montar({ gaveta: 'sabe' });
      expect(no('[role="dialog"]').textContent).toContain('PAGINA.SABE.TITULO');
      await clicar('[data-fechar]');
      expect(no('[role="dialog"]')).toBeNull();
      expect(router.replace).toHaveBeenCalledWith({
        name: 'autonomia_agent_panel',
        params: { agentId: '7' },
      });
      wrapper.unmount();
    });

    // #1370 — `?gaveta=` (a volta do assistente de páginas de agendamento) abre a gaveta uma vez:
    // a consulta sai da URL ao abrir, sem levar o resto dela.
    it('opens a drawer from ?gaveta= and drops only that query from the URL', async () => {
      rota.query = { gaveta: 'sabe', origem: 'x' };
      const wrapper = await montar({ gaveta: 'sabe' });
      expect(no('[role="dialog"]').textContent).toContain('PAGINA.SABE.TITULO');
      expect(router.replace).toHaveBeenCalledWith({ query: { origem: 'x' } });
      delete rota.query;
      wrapper.unmount();
    });

    // #1525 — o módulo de Cotação e o cartão da lista chegam por /channels com a Lia parada e sem canal:
    // abre a escolha de canal que liga (a mesma do "Escolher canal"), não a gaveta só de leitura.
    it('opens the channel choice that starts answering for a stopped agent on the old channels tab', async () => {
      preparar({
        agente: bia({
          agent_type: 'insurance_quote',
          status: 'paused',
          enabled: false,
          channels_count: 0,
          tem_onde_trabalhar: false,
        }),
        canais: [{ inbox_id: 2, name: 'Instagram', occupied_by: null }],
      });
      rota.params = { agentId: '7', tab: 'channels' };
      const wrapper = await montar({ gaveta: 'onde' });
      expect(no('[role="dialog"] [data-confirmar]').textContent).toContain(
        'PAGINA.ONDE.COMECAR'
      );
      wrapper.unmount();
    });

    it('keeps where and when for an answering agent on the old channels tab', async () => {
      rota.params = { agentId: '7', tab: 'channels' };
      const wrapper = await montar({ gaveta: 'onde' });
      // A gaveta de onde e quando no modo 'alterar': o título dela (o modo 'voltar' usa ONDE_QUANDO.TITULO)
      // e o "Salvar", nunca o começar/voltar a atender.
      const gaveta = no('[role="dialog"]').textContent;
      expect(gaveta).toContain('PAGINA.ONDE.TITULO');
      expect(gaveta).not.toContain('ONDE_QUANDO.TITULO');
      const confirmar = no('[role="dialog"] [data-confirmar]').textContent;
      expect(confirmar).toContain('PAGINA.ONDE.SALVAR');
      expect(confirmar).not.toContain('PAGINA.ONDE.VOLTAR');
      expect(confirmar).not.toContain('PAGINA.ONDE.COMECAR');
      wrapper.unmount();
    });

    it('opens the conversations of the week for the old performance tab', async () => {
      agentesApi.analyticsConversations.mockResolvedValue({
        data: { payload: [] },
      });
      rota.params = { agentId: '7', tab: 'performance' };
      const wrapper = await montar({ gaveta: 'conversas' });
      expect(no('[role="dialog"]').textContent).toContain('CONVERSAS.TITULO');
      wrapper.unmount();
    });
  });

  describe('cotação e interno', () => {
    // #3504: a Lia tem a página base dos modelos, com a base oficial travada; a instrução e as versões não mudam.
    it('gives the quoting agent the base page, with the official base locked', async () => {
      preparar({ agente: bia({ agent_type: 'insurance_quote' }) });
      const wrapper = await montar();
      expect(no('[data-bloco="testar"]')).toBeNull();
      expect(no('[data-acao-principal]')).toBeNull();
      expect(no('[data-linha="sabe"]')).not.toBeNull();
      expect(no('[data-linha="onde"]')).not.toBeNull();
      expect(no('[data-linha="base-oficial"]')).not.toBeNull();
      // "Ver a cotação" só para quem abre a Cotação (este usuário não tem a permissão).
      expect(no('[data-abrir-cotacao]')).toBeNull();
      await clicar('[data-mais]');
      expect(todos('[role="menuitem"]').map(i => i.dataset.item)).toEqual([
        'foto',
      ]);
      expect(faqApi.list).not.toHaveBeenCalled();
      wrapper.unmount();
    });

    // #3518: as escolhas da corretora ficam em "Corretora e equipe", e cada "Alterar" abre a gaveta daquela parte.
    it('shows the brokerage and team block of the quoting agent and opens its drawer', async () => {
      preparar({
        agente: bia({
          agent_type: 'insurance_quote',
          cotacao: {
            nome_corretora: 'Corretora Exemplo',
            comportamento: 'consultivo',
            horario: 'de segunda a sexta, das 09h às 18h',
          },
        }),
      });
      const wrapper = await montar();
      expect(no('[data-corretora-e-equipe]').textContent).toContain(
        'Corretora Exemplo'
      );
      expect(no('[data-linha="jeito"]')).toBeNull();
      await clicar('[data-alterar-corretora]');
      expect(no('[data-campo="nome_corretora"]').value).toBe(
        'Corretora Exemplo'
      );
      expect(no('[data-salvar-cotacao]')).not.toBeNull();
      wrapper.unmount();
    });

    it('links the performance panel for a support agent, never for the quoting agent (#2251)', async () => {
      const ligarPainel = () => {
        store.state.getCurrentAccountId = 1;
        store.state['accounts/getAccount'] = () => ({
          autonomia_agents_enabled: true,
          features: {
            autonomia_agents_journey: true,
            agentes_painel_desempenho: true,
          },
        });
      };
      preparar({ agente: bia() });
      ligarPainel();
      const atendimento = await montar();
      expect(no('[data-ver-tudo]')).not.toBeNull();
      atendimento.unmount();

      preparar({ agente: bia({ agent_type: 'insurance_quote' }) });
      ligarPainel();
      const cotacao = await montar();
      expect(no('[data-ver-tudo]')).toBeNull();
      cotacao.unmount();
    });

    it('shows an active quoting agent as answering and lets it stop', async () => {
      preparar({ agente: bia({ agent_type: 'insurance_quote' }) });
      const wrapper = await montar();
      expect(no('[role="switch"]').getAttribute('aria-checked')).toBe('true');
      expect(no('[data-faixa-parado]')).toBeNull();
      await clicar('[role="switch"]');
      expect(no('dialog[open]').textContent).toContain('PARAR.TITULO');
      wrapper.unmount();
    });

    it('keeps the Team copilot answering without a channel (#1366)', async () => {
      preparar({
        agente: bia({
          actuation: 'internal',
          channels_count: 0,
          tem_onde_trabalhar: true,
        }),
      });
      const wrapper = await montar();
      expect(no('[role="switch"]').getAttribute('aria-checked')).toBe('true');
      expect(no('[data-heroi] [data-onde]')).toBeNull();
      wrapper.unmount();
    });

    it('starts an internal agent without a channel', async () => {
      preparar({
        agente: bia({
          actuation: 'internal',
          status: 'paused',
          channels_count: 0,
        }),
      });
      const wrapper = await montar();
      expect(no('[data-linha="onde"]')).toBeNull();
      expect(no('[data-heroi] [data-onde]')).toBeNull();
      await clicar('[role="switch"]');
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
        id: 7,
        enabled: true,
        status: 'active',
      });
      wrapper.unmount();
    });
  });

  it('stops the sources poll when leaving the page', async () => {
    const wrapper = await montar();
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/fetch', {
      agentId: 7,
    });
    wrapper.unmount();
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaSources/stopPolling');
    await nextTick();
  });

  // #1253 — Marca reuniões só com a agenda nova na conta (crm_booking_v2 + calendário da instalação).
  describe('marca reuniões', () => {
    const ligarAgendaNova = ligada => {
      window.globalConfig = { CRM_CALENDAR_MEETINGS_ENABLED: 'true' };
      store.state.getCurrentAccountId = 1;
      store.state['accounts/getAccount'] = () => ({
        features: { crm_booking_v2: ligada },
      });
    };

    beforeEach(() => {
      paginasApi.get.mockReset();
      paginasApi.get.mockResolvedValue({
        data: { payload: [{ id: 3, title: 'Visita', enabled: true }] },
      });
    });
    afterEach(() => {
      delete window.globalConfig;
    });

    it('shows the line and opens the booking drawer for who manages', async () => {
      ligarAgendaNova(true);
      const wrapper = await montar();
      expect(no('[data-linha="agenda"]')).not.toBeNull();
      await clicar('[data-alterar="agenda"]');
      expect(no('[role="dialog"]').textContent).toContain(
        'GAVETA_AGENDA.TITULO'
      );
      expect(no('[data-salvar]')).not.toBeNull();
      wrapper.unmount();
    });

    it('shows nothing new, and reads no pages, with the account flag off', async () => {
      ligarAgendaNova(false);
      const wrapper = await montar();
      expect(no('[data-linha="agenda"]')).toBeNull();
      expect(paginasApi.get).not.toHaveBeenCalled();
      wrapper.unmount();
    });

    it('hides the line when the pages API answers an error', async () => {
      ligarAgendaNova(true);
      paginasApi.get.mockRejectedValue(new Error('404'));
      const wrapper = await montar();
      expect(no('[data-linha="agenda"]')).toBeNull();
      wrapper.unmount();
    });

    it('gives view-only seats the line without the change button', async () => {
      estado.podeGerenciar = false;
      ligarAgendaNova(true);
      const wrapper = await montar();
      expect(no('[data-linha="agenda"]')).not.toBeNull();
      expect(no('[data-alterar="agenda"]')).toBeNull();
      wrapper.unmount();
    });

    // #3504: a Lia marca reuniões como os outros agentes.
    it('has the booking line for the quoting agent too', async () => {
      preparar({ agente: bia({ agent_type: 'insurance_quote' }) });
      ligarAgendaNova(true);
      const wrapper = await montar();
      expect(no('[data-linha="agenda"]')).not.toBeNull();
      wrapper.unmount();
    });
  });

  // O agente externo aparece para o cliente com a foto do canal conectado; o interno tem foto própria.
  describe('foto do canal', () => {
    const FOTO_CANAL = 'https://x/whats.png';
    const comFotoNoCanal = (extra = {}) =>
      preparar({
        agente: bia({ avatar_url: 'https://x/propria.png' }),
        caixas: [
          { id: 1, working_hours_enabled: false, avatar_url: FOTO_CANAL },
        ],
        ...extra,
      });
    const fotoDoHeroi = () =>
      no('[data-heroi] [data-avatar] img')?.getAttribute('src');

    it('shows the channel photo in the hero and offers only the name', async () => {
      comFotoNoCanal();
      const wrapper = await montar();
      expect(fotoDoHeroi()).toBe(FOTO_CANAL);

      await clicar('[data-mais]');
      const item = no('[data-item="foto"]');
      expect(item.textContent).toContain('FOTO.TITULO_NOME');
      item.click();
      await flushPromises();

      const gaveta = no('[role="dialog"]');
      expect(gaveta.textContent).toContain('FOTO.TITULO_NOME');
      expect(gaveta.querySelector('[data-trocar-foto]')).toBeNull();
      expect(gaveta.querySelector('[data-tirar-foto]')).toBeNull();
      expect(gaveta.querySelector('[data-seletor]')).toBeNull();
      expect(
        gaveta.querySelector('[data-avatar] img').getAttribute('src')
      ).toBe(FOTO_CANAL);
      expect(
        gaveta.querySelector('[data-foto-do-canal]').textContent
      ).toContain('FOTO.FOTO_DO_CANAL');
      wrapper.unmount();
    });

    it('falls back to the agent photo when the inbox has none', async () => {
      comFotoNoCanal({
        caixas: [{ id: 1, working_hours_enabled: false, avatar_url: '' }],
      });
      const wrapper = await montar();
      expect(fotoDoHeroi()).toBe('https://x/propria.png');
      wrapper.unmount();
    });

    it('uses the first inbox, in the order of "Answers on…", with more than one', async () => {
      comFotoNoCanal({
        canais: [
          {
            inbox_id: 2,
            name: 'Instagram',
            occupied_by: { kind: 'agent', agent_id: 7 },
          },
          L2[0],
        ],
        caixas: [
          { id: 1, working_hours_enabled: false, avatar_url: FOTO_CANAL },
          {
            id: 2,
            working_hours_enabled: false,
            avatar_url: 'https://x/i.png',
          },
        ],
      });
      const wrapper = await montar();
      expect(fotoDoHeroi()).toBe('https://x/i.png');
      wrapper.unmount();
    });

    it('keeps the own photo and "Change photo" for the internal agent', async () => {
      comFotoNoCanal({
        agente: bia({
          actuation: 'internal',
          channels_count: 0,
          avatar_url: 'https://x/propria.png',
        }),
      });
      const wrapper = await montar();
      expect(fotoDoHeroi()).toBe('https://x/propria.png');
      await clicar('[data-mais]');
      const item = no('[data-item="foto"]');
      expect(item.textContent).toContain('FOTO.TITULO');
      expect(item.textContent).not.toContain('TITULO_NOME');
      item.click();
      await flushPromises();
      expect(no('[role="dialog"] [data-trocar-foto]')).not.toBeNull();
      expect(no('[data-foto-do-canal]')).toBeNull();
      wrapper.unmount();
    });

    it('keeps the quoting agent with its own photo and "Photo and name"', async () => {
      comFotoNoCanal({
        agente: bia({
          agent_type: 'insurance_quote',
          avatar_url: 'https://x/propria.png',
        }),
      });
      const wrapper = await montar();
      expect(fotoDoHeroi()).toBe('https://x/propria.png');
      await clicar('[data-mais]');
      expect(no('[data-item="foto"]').textContent).not.toContain('TITULO_NOME');
      wrapper.unmount();
    });

    it('goes from the drawer note to Mudar conversando, like the hero button', async () => {
      comNotaDaGaveta();
      onTestFinished(semMensagens);
      comFotoNoCanal();
      const wrapper = await montar();
      await clicar('[data-mais]');
      await clicar('[data-item="foto"]');
      const link = no('[role="dialog"] [data-ir-mudar]');
      expect(link.textContent).toContain('FOTO.NOTA_ACAO');
      await clicar('[data-ir-mudar]');
      expect(no('[role="dialog"]')).toBeNull();
      expect(no('[data-heroi]')).toBeNull();
      expect(no('[data-abertura]')).not.toBeNull();
      wrapper.unmount();
    });

    it('shows "Mudar conversando" only in bold for an agent written by hand', async () => {
      comNotaDaGaveta();
      onTestFinished(semMensagens);
      comFotoNoCanal({ agente: bia({ mode: 'manual' }) });
      const wrapper = await montar();
      await clicar('[data-mais]');
      await clicar('[data-item="foto"]');
      expect(no('[data-ir-mudar]')).toBeNull();
      expect(no('[role="dialog"] [data-acao-texto]').textContent).toContain(
        'FOTO.NOTA_ACAO'
      );
      wrapper.unmount();
    });

    it('shows the channel photo to view-only seats, with nothing to write', async () => {
      estado.podeGerenciar = false;
      comFotoNoCanal();
      const wrapper = await montar();
      expect(fotoDoHeroi()).toBe(FOTO_CANAL);
      await clicar('[data-mais]');
      expect(no('[data-item="foto"]')).toBeNull();
      wrapper.unmount();
    });
  });

  // Regressão do piloto (conta 16): o painel antigo tinha a aba "Ferramentas" para o SuperAdmin que
  // gerencia; a página nova a oferece em "Mais opções", numa gaveta com o PanelTools existente.
  describe('ferramentas (SuperAdmin)', () => {
    const comoSuperAdmin = () => {
      store.state.getCurrentUser = { id: 1, type: 'SuperAdmin' };
      agentesApi.getTools.mockResolvedValue({ data: { payload: [] } });
    };

    it('lets a SuperAdmin open Tools from More options, in a trapped drawer', async () => {
      comoSuperAdmin();
      const wrapper = await montar();
      await clicar('[data-mais]');
      expect(todos('[role="menuitem"]').map(i => i.dataset.item)).toEqual([
        'foto',
        'versoes',
        'instrucoes',
        'ferramentas',
        'excluir',
      ]);
      expect(no('[data-item="ferramentas"]').textContent).toContain(
        'FERRAMENTAS.MENU'
      );
      await clicar('[data-item="ferramentas"]');
      const gaveta = no('[role="dialog"]');
      expect(gaveta.getAttribute('aria-modal')).toBe('true');
      expect(gaveta.textContent).toContain('FERRAMENTAS.TITULO');
      expect(gaveta.querySelector('[data-ferramentas]')).not.toBeNull();
      expect(agentesApi.getTools).toHaveBeenCalledWith(7);
      wrapper.unmount();
    });

    it('hides Tools from an account admin who is not SuperAdmin', async () => {
      store.state.getCurrentUser = {
        id: 2,
        type: 'User',
        role: 'administrator',
      };
      const wrapper = await montar({ gaveta: 'ferramentas' });
      expect(no('[role="dialog"]')).toBeNull();
      await clicar('[data-mais]');
      expect(no('[data-item="ferramentas"]')).toBeNull();
      expect(agentesApi.getTools).not.toHaveBeenCalled();
      wrapper.unmount();
    });

    it('hides Tools from a SuperAdmin seat that only views', async () => {
      comoSuperAdmin();
      estado.podeGerenciar = false;
      const wrapper = await montar();
      await clicar('[data-mais]');
      expect(no('[data-item="ferramentas"]')).toBeNull();
      wrapper.unmount();
    });

    it('offers Tools on the quoting agent too, like the old panel', async () => {
      preparar({ agente: bia({ agent_type: 'insurance_quote' }) });
      comoSuperAdmin();
      const wrapper = await montar();
      await clicar('[data-mais]');
      expect(todos('[role="menuitem"]').map(i => i.dataset.item)).toEqual([
        'foto',
        'ferramentas',
      ]);
      wrapper.unmount();
    });

    it('opens Tools from the old :tab "tools" for a SuperAdmin', async () => {
      comoSuperAdmin();
      const wrapper = await montar({ gaveta: 'ferramentas' });
      expect(no('[role="dialog"] [data-ferramentas]')).not.toBeNull();
      wrapper.unmount();
    });
  });

  // #1433 (tema 13) — agente da equipe: "Na equipe", "Onde {nome} trabalha" (caixa e papel) e "Mudar"
  // direto nos passos do agente da equipe.
  // #1433 ("a, para todos os agentes"): quem atende primeiro também recebe em outras caixas quando alguém
  // passa — a seção na gaveta "Onde e quando" e a linha no resumo. Só com a Fase 2.
  describe('também recebe em outras caixas', () => {
    const COM_AREA = [
      ...L2,
      {
        inbox_id: 3,
        name: 'WhatsApp dos Jardins',
        occupied_by: {
          kind: 'agent',
          agent_id: 9,
          agent_name: 'Duda',
          operating: true,
        },
        areas: [{ agent_id: 7, agent_name: 'Bia', operating: true }],
      },
      {
        inbox_id: 4,
        name: 'WhatsApp Recepção',
        occupied_by: null,
        so_de_pessoas: true,
      },
    ];
    const ligarFase2 = ligada => {
      store.state.getCurrentAccountId = 1;
      store.state['accounts/getAccount'] = () => ({
        autonomia_agents_fase2: ligada,
      });
    };

    it('shows the other inboxes in the summary and the section in the drawer', async () => {
      preparar({ canais: COM_AREA });
      ligarFase2(true);
      const wrapper = await montar();
      // #1720, com a Fase 2: uma linha só, a mesma do herói.
      expect(
        no('[data-linha="onde"] [data-resumo-onde]').textContent
      ).toContain('BLOCO_ONDE.PRIMEIRO_E_RECEBE');
      expect(no('[data-heroi] [data-onde]').textContent).toContain(
        'BLOCO_ONDE.PRIMEIRO_E_RECEBE'
      );
      await clicar('[data-alterar="onde"]');
      const secao = no('aside[role="dialog"] [data-tambem-recebe]');
      expect(secao).not.toBeNull();
      expect(
        secao.querySelector('[data-opcao="3"]').getAttribute('aria-checked')
      ).toBe('true');
      expect(
        secao.querySelector('[data-opcao="4"]').getAttribute('aria-disabled')
      ).toBeNull();
      expect(secao.querySelector('[data-opcao="1"]')).toBeNull();
      wrapper.unmount();
    });

    it('reads the agent again after saving where it answers (the server may have stopped it)', async () => {
      canaisApi.ondeAtende.mockResolvedValue({});
      preparar({ canais: COM_AREA });
      ligarFase2(true);
      const wrapper = await montar();
      await clicar('[data-alterar="onde"]');
      await clicar('aside[role="dialog"] [data-confirmar]');

      expect(canaisApi.ondeAtende).toHaveBeenCalledWith(
        7,
        expect.objectContaining({ primeiroInboxId: 1, manterPrimeiro: true })
      );
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/show', 7);
      wrapper.unmount();
    });

    it('with the Fase 2, a stopped agent hero lists the channels and never says "answers first"', async () => {
      preparar({ agente: bia({ status: 'paused' }), canais: COM_AREA });
      ligarFase2(true);
      const wrapper = await montar();
      const heroi = no('[data-heroi] [data-onde]').textContent;
      expect(heroi).toContain('BLOCO_ONDE.PARADO');
      expect(heroi).not.toContain('BLOCO_ONDE.PRIMEIRO');
      expect(no('[data-resumo-onde]').textContent).toContain(
        'BLOCO_ONDE.PARADO'
      );
      wrapper.unmount();
    });

    it('the quote agent (Lia) gets the section too', async () => {
      preparar({
        agente: bia({ name: 'Lia', agent_type: 'insurance_quote' }),
        canais: COM_AREA,
      });
      ligarFase2(true);
      const wrapper = await montar();
      await clicar('[data-alterar="onde"]');
      expect(no('aside[role="dialog"] [data-tambem-recebe]')).not.toBeNull();
      wrapper.unmount();
    });

    it('without the Fase 2, nothing changes (no regression)', async () => {
      preparar({ canais: COM_AREA });
      ligarFase2(false);
      const wrapper = await montar();
      expect(no('[data-tambem-recebe]')).toBeNull();
      // #1720: sem a Fase 2, os textos de antes (herói e resumo) e a gaveta de antes.
      expect(no('[data-heroi] [data-onde]').textContent).toContain(
        'PAGINA.RESPONDE_NO'
      );
      expect(no('[data-linha="onde"]').textContent).toContain(
        'PAGINA.BLOCO_ONDE.TEXTO'
      );
      expect(no('[data-resumo-onde]')).toBeNull();
      await clicar('[data-alterar="onde"]');
      expect(no('aside[role="dialog"]')).not.toBeNull();
      expect(no('[data-tambem-recebe]')).toBeNull();
      expect(no('aside[role="dialog"] [data-nao-atender]')).not.toBeNull();
      expect(no('aside[role="dialog"] [data-primeiro]')).toBeNull();
      wrapper.unmount();
    });
  });

  describe('agente da equipe', () => {
    const L2_EQUIPE = [
      {
        inbox_id: 1,
        name: 'WhatsApp do Centro',
        channel_type: 'Channel::Whatsapp',
        occupied_by: {
          kind: 'agent',
          agent_id: 3,
          agent_name: 'Sofia',
          operating: true,
        },
        areas: [{ agent_id: 7, agent_name: 'Bia', operating: true }],
      },
      {
        inbox_id: 2,
        name: 'Instagram',
        channel_type: 'Channel::Instagram',
        occupied_by: {
          kind: 'agent',
          agent_id: 4,
          agent_name: 'Leo',
          operating: true,
        },
        areas: [],
      },
      { inbox_id: 5, name: 'Site', occupied_by: null, areas: [] },
    ];

    const prepararEquipe = (extra = {}) =>
      preparar({
        agente: bia({ na_equipe: true, tem_onde_trabalhar: true, ...extra }),
        canais: L2_EQUIPE,
      });
    const ligarFase2 = ligada => {
      store.state.getCurrentAccountId = 1;
      store.state['accounts/getAccount'] = () => ({
        autonomia_agents_fase2: ligada,
      });
    };

    it('says "Na equipe" (switch on), where it receives, and never the parked banner', async () => {
      prepararEquipe();
      const wrapper = await montar();
      expect(no('[data-interruptor]').getAttribute('aria-checked')).toBe(
        'true'
      );
      expect(no('[data-interruptor]').textContent).toContain(
        'AGENTS.JORNADA.STATUS.NA_EQUIPE'
      );
      expect(no('[data-heroi] [data-onde]').textContent).toContain(
        'AGENTS.JORNADA.CARTAO.RECEBE_EM'
      );
      expect(no('[data-faixa-parado]')).toBeNull();
      wrapper.unmount();
    });

    it('swaps "Onde e quando responde" for "Onde {nome} trabalha", with only the inbox and the role', async () => {
      prepararEquipe();
      const wrapper = await montar();
      const bloco = no('[data-linha="onde-trabalha"]');
      expect(bloco.textContent).toContain('AGENTS.JORNADA.ONDE.TITULO');
      expect(bloco.textContent).toContain('WhatsApp do Centro');
      expect(bloco.textContent).toContain('AGENTS.JORNADA.ONDE.RECEBE');
      expect(bloco.textContent).not.toContain('Instagram');
      expect(no('[data-linha="onde"]')).toBeNull();
      wrapper.unmount();
    });

    it('"Mudar" opens straight in the team steps, saves the change and reads the agent again', async () => {
      prepararEquipe();
      const wrapper = await montar();
      await clicar('[data-mudar-equipe]');
      expect(no('[data-equipe-canais]').dataset.passo).toBe('canais');
      expect(no('[data-opcao="1"]').getAttribute('aria-checked')).toBe('true');
      expect(no('[data-opcao="5"]').getAttribute('aria-disabled')).toBe('true');

      await clicar('[data-opcao="2"]');
      await clicar('[data-seguir-equipe]');
      expect(no('[data-equipe-canais]').dataset.passo).toBe('confira');
      await clicar('[data-seguir-equipe]');

      expect(canaisApi.connect).toHaveBeenCalledWith(7, 2, { papel: 'area' });
      expect(canaisApi.disconnect).not.toHaveBeenCalled();
      expect(alerta).toHaveBeenCalledWith('AGENTS.JORNADA.EQUIPE.FEITO');
      expect(no('[data-equipe-canais]')).toBeNull();
      wrapper.unmount();
    });

    it('with the Fase 2, the hero says the same line: receives when someone hands over', async () => {
      prepararEquipe();
      ligarFase2(true);
      const wrapper = await montar();
      expect(no('[data-interruptor]').textContent).toContain(
        'AGENTS.JORNADA.STATUS.NA_EQUIPE'
      );
      expect(no('[data-heroi] [data-onde]').textContent).toContain(
        'PAGINA.BLOCO_ONDE.RECEBE'
      );
      wrapper.unmount();
    });

    it('uses "Onde e quando responde" and the same drawer, answering "Não" with its team inboxes', async () => {
      prepararEquipe();
      ligarFase2(true);
      const wrapper = await montar();
      expect(no('[data-linha="onde-trabalha"]')).toBeNull();
      expect(
        no('[data-linha="onde"] [data-resumo-onde]').textContent
      ).toContain('BLOCO_ONDE.RECEBE');
      await clicar('[data-alterar="onde"]');
      const gaveta = no('aside[role="dialog"]');
      expect(gaveta.textContent).toContain('PAGINA.ONDE.TITULO');
      const nao = [...gaveta.querySelectorAll('[role="radio"]')].find(item =>
        item.textContent.includes('PRIMEIRO_NAO')
      );
      expect(nao.getAttribute('aria-checked')).toBe('true');
      expect(
        gaveta.querySelector('[data-opcao="1"]').getAttribute('aria-checked')
      ).toBe('true');
      await clicar('aside[role="dialog"] [data-confirmar]');
      expect(canaisApi.ondeAtende).toHaveBeenCalledWith(7, {
        primeiroInboxId: null,
        manterPrimeiro: false,
        areaInboxIds: [1],
        responseWindow: 'always',
        parar: false,
      });
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/show', 7);
      wrapper.unmount();
    });

    it('without the inbox reading, says only that it receives when someone hands over', async () => {
      prepararEquipe();
      ligarFase2(true);
      canaisApi.get.mockRejectedValue(new Error('500'));
      jornadaApi.canaisOcupados.mockRejectedValue(new Error('500'));
      const wrapper = await montar();
      expect(no('[data-heroi] [data-onde]').textContent).toContain(
        'AGENTS.JORNADA.ONDE.RECEBE'
      );
      expect(no('[data-heroi] [data-onde]').textContent).not.toContain(
        'NENHUM_LUGAR'
      );
      wrapper.unmount();
    });

    it('turning a stopped team agent back on does not ask for an inbox', async () => {
      prepararEquipe({ status: 'paused', enabled: false });
      const wrapper = await montar();
      expect(no('[data-faixa-parado]')).not.toBeNull();
      await clicar('[data-interruptor]');
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
        id: 7,
        enabled: true,
        status: 'active',
      });
      expect(no('aside[role="dialog"]')).toBeNull();
      wrapper.unmount();
    });

    it('keeps the main agent page as it was (no regression)', async () => {
      const wrapper = await montar();
      expect(no('[data-linha="onde"]')).not.toBeNull();
      expect(no('[data-linha="onde-trabalha"]')).toBeNull();
      expect(no('[data-interruptor]').textContent).toContain(
        'AGENTS.JORNADA.STATUS.ATENDENDO'
      );
      wrapper.unmount();
    });
  });

  // Tema 14 (#1434) — a página do ajudante: "Ajudando", sem "Testar" (como cliente) e sem "Quando passa para a
  // equipe"; "Quem {nome} ajuda" e "Quando chamar", com "Mudar" abrindo direto os passos do ajudante.
  describe('ajudante', () => {
    const CLARA = { id: 3, name: 'Clara' };
    const BRUNO = { id: 4, name: 'Bruno' };
    const DA_CONTA = [
      { ...bia({ id: 3, name: 'Clara' }) },
      { ...bia({ id: 4, name: 'Bruno' }) },
      bia({ id: 5, name: 'Ana', actuation: 'internal' }),
      bia({ id: 6, name: 'Lia', agent_type: 'insurance_quote' }),
    ];
    const ajudanteBia = (extra = {}) =>
      bia({
        actuation: 'internal',
        ajudante: true,
        ajuda: [CLARA, BRUNO],
        tem_onde_trabalhar: true,
        channels_count: 0,
        ...extra,
      });

    const prepararAjudante = (extra = {}) => {
      preparar({ agente: ajudanteBia(extra), canais: [] });
      agentesApi.getAjuda.mockResolvedValue({
        data: { quando: 'Dúvidas de troca', principais: [CLARA, BRUNO] },
      });
      agentesApi.updateAjuda.mockReset();
      agentesApi.updateAjuda.mockResolvedValue({
        data: { quando: 'Dúvidas de prazo', principais: [CLARA] },
      });
      const original = store.dispatch.getMockImplementation();
      store.dispatch.mockImplementation(async (acao, dados) => {
        if (acao === 'autonomiaAgents/get') {
          store.state['autonomiaAgents/getRecords'] = [
            ...DA_CONTA,
            ajudanteBia(extra),
          ];
          return null;
        }
        return original(acao, dados);
      });
    };

    it('says "Ajudando" (switch on, named for helping agents) and who it helps in the hero', async () => {
      prepararAjudante();
      const wrapper = await montar();
      const interruptor = no('[data-interruptor]');
      expect(interruptor.getAttribute('aria-checked')).toBe('true');
      expect(interruptor.textContent).toContain(
        'AGENTS.JORNADA.STATUS.AJUDANDO'
      );
      expect(interruptor.getAttribute('aria-label')).toBe(
        'AGENTS.JORNADA.PAGINA.INTERRUPTOR_AJUDANTE'
      );
      expect(no('[data-heroi] [data-onde]').textContent).toContain(
        'AGENTS.JORNADA.ONDE.AJUDA'
      );
      expect(no('[data-faixa-parado]')).toBeNull();
      wrapper.unmount();
    });

    it('hides "Testar" as a customer and "Quando passa para a equipe", and shows who it helps and when to call', async () => {
      prepararAjudante();
      const wrapper = await montar();
      expect(no('[data-bloco="testar"]')).toBeNull();
      expect(no('[data-bloco="passa"]')).toBeNull();
      expect(no('[data-linha="onde"]')).toBeNull();
      expect(no('[data-linha="quem-ajuda"]').textContent).toContain(
        'AGENTS.JORNADA.AJUDANTE.QUEM_AJUDA'
      );
      expect(no('[data-quem-ajuda]').textContent).toContain('Clara, Bruno');
      expect(agentesApi.getAjuda).toHaveBeenCalledWith(7);
      expect(no('[data-quando-chamar]').textContent).toContain(
        'Dúvidas de troca'
      );
      // O que sabe e o jeito de falar continuam.
      expect(no('[data-linha="sabe"]')).not.toBeNull();
      expect(no('[data-linha="jeito"]')).not.toBeNull();
      wrapper.unmount();
    });

    it('"Mudar" on "Quando chamar" opens straight in the second step and saves with one PUT', async () => {
      prepararAjudante();
      const wrapper = await montar();
      await clicar('[data-mudar-ajuda="quando"]');
      expect(no('[data-ajudante-passos]').dataset.passo).toBe('quando');
      const campo = no('[data-quando]');
      expect(campo.value).toBe('Dúvidas de troca');
      campo.value = 'Dúvidas de prazo';
      campo.dispatchEvent(new Event('input'));
      await flushPromises();
      await clicar('[data-seguir-ajudante]');

      expect(agentesApi.updateAjuda).toHaveBeenCalledWith(7, {
        principalIds: [3, 4],
        quando: 'Dúvidas de prazo',
      });
      expect(alerta).toHaveBeenCalledWith('AGENTS.JORNADA.AJUDANTE.FEITO');
      expect(no('[data-ajudante-passos]')).toBeNull();
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/show', 7);
      wrapper.unmount();
    });

    it('"Mudar" on who it helps reads the account agents, keeps the copilot out and the quote agent locked with the reason', async () => {
      prepararAjudante();
      const wrapper = await montar();
      await clicar('[data-mudar-ajuda="quem"]');
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/get');
      expect(no('[data-ajudante-passos]').dataset.passo).toBe('quem');
      expect(no('[data-opcao="3"]').getAttribute('aria-checked')).toBe('true');
      expect(no('[data-opcao="5"]')).toBeNull();
      expect(no('[data-opcao="7"]')).toBeNull();
      expect(no('[data-opcao="6"]').getAttribute('aria-disabled')).toBe('true');
      expect(no('[data-aviso-ajudante]').textContent).toContain(
        'AGENTS.JORNADA.AJUDANTE.AVISO'
      );

      await clicar('[data-opcao="4"]');
      await clicar('[data-seguir-ajudante]');
      await clicar('[data-seguir-ajudante]');
      expect(agentesApi.updateAjuda).toHaveBeenCalledWith(7, {
        principalIds: [3],
        quando: 'Dúvidas de troca',
      });
      wrapper.unmount();
    });

    it('keeps the drawer open with the server reason when the change is refused', async () => {
      prepararAjudante();
      agentesApi.updateAjuda.mockRejectedValue({
        response: {
          status: 422,
          data: { error: 'Ajudante não chama outro ajudante.' },
        },
      });
      const wrapper = await montar();
      await clicar('[data-mudar-ajuda="quando"]');
      await clicar('[data-seguir-ajudante]');
      expect(no('[data-erro-salvar]').textContent).toContain(
        'Ajudante não chama outro ajudante.'
      );
      expect(no('[data-ajudante-passos]')).not.toBeNull();
      expect(alerta).not.toHaveBeenCalled();
      wrapper.unmount();
    });

    it('stopping speaks of helping, never of answering nor of conversations going to the team', async () => {
      prepararAjudante();
      const wrapper = await montar();
      await clicar('[role="switch"]');
      const dialogo = no('dialog[open]').textContent;
      expect(dialogo).toContain(
        'AGENTS.JORNADA.AJUDANTE.INTERRUPTOR.PARAR_TITULO'
      );
      expect(dialogo).toContain(
        'AGENTS.JORNADA.AJUDANTE.INTERRUPTOR.PARAR_TEXTO'
      );
      expect(dialogo).not.toContain('PAGINA.PARAR.TEXTO');
      await clicar('dialog[open] [data-confirmar]');
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
        id: 7,
        status: 'paused',
      });
      expect(alerta).toHaveBeenCalledWith(
        'AGENTS.JORNADA.AJUDANTE.INTERRUPTOR.PARAR_FEITO'
      );
      wrapper.unmount();
    });

    it('turning a stopped helper back on says it helps again, without asking for an inbox', async () => {
      prepararAjudante({ status: 'paused', enabled: false });
      const wrapper = await montar();
      await clicar('[role="switch"]');
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
        id: 7,
        enabled: true,
        status: 'active',
      });
      expect(alerta).toHaveBeenCalledWith(
        'AGENTS.JORNADA.AJUDANTE.INTERRUPTOR.VOLTOU'
      );
      expect(no('[data-ajudante-passos]')).toBeNull();
      wrapper.unmount();
    });

    it('a stopped helper with nobody to help opens "who it helps" instead of turning on, and turns on after saving', async () => {
      prepararAjudante({ status: 'paused', enabled: false, ajuda: [] });
      const wrapper = await montar();
      await clicar('[role="switch"]');
      expect(no('[data-ajudante-passos]').dataset.passo).toBe('quem');
      expect(
        store.dispatch.mock.calls.some(
          ([acao]) => acao === 'autonomiaAgents/update'
        )
      ).toBe(false);

      await clicar('[data-opcao="3"]');
      await clicar('[data-seguir-ajudante]');
      await clicar('[data-seguir-ajudante]');
      expect(agentesApi.updateAjuda).toHaveBeenCalledWith(7, {
        principalIds: [3],
        quando: 'Dúvidas de troca',
      });
      expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
        id: 7,
        enabled: true,
        status: 'active',
      });
      expect(alerta).toHaveBeenCalledWith(
        'AGENTS.JORNADA.AJUDANTE.INTERRUPTOR.VOLTOU'
      );
      wrapper.unmount();
    });

    it('a view only seat reads who it helps without any "Mudar"', async () => {
      estado.podeGerenciar = false;
      prepararAjudante();
      const wrapper = await montar();
      expect(no('[data-quem-ajuda]').textContent).toContain('Clara, Bruno');
      expect(no('[data-mudar-ajuda]')).toBeNull();
      wrapper.unmount();
    });

    it('keeps the team copilot page as it was: testing and no "Quem ajuda"', async () => {
      preparar({
        agente: bia({ actuation: 'internal', ajudante: false, ajuda: [] }),
        canais: [],
      });
      agentesApi.getAjuda.mockReset();
      const wrapper = await montar();
      expect(no('[data-bloco="testar"]')).not.toBeNull();
      expect(no('[data-linha="quem-ajuda"]')).toBeNull();
      expect(agentesApi.getAjuda).not.toHaveBeenCalled();
      expect(no('[data-interruptor]').getAttribute('aria-label')).toBe(
        'AGENTS.JORNADA.PAGINA.INTERRUPTOR'
      );
      wrapper.unmount();
    });
  });

  // #1429 F3 — a linha "Base de seguros", só com a Fase 2 e fora da Lia.
  describe('base de seguros', () => {
    const comFase2 = () => {
      store.state['accounts/getAccount'] = () => ({
        autonomia_agents_fase2: true,
      });
      store.state.getCurrentAccountId = 1;
    };
    const semBase = {
      situacao: 'sem_base',
      atual: null,
      nova: { segmento: 'seguros/corretora', data: '2026-10-21', versao: 'v' },
      pode_atualizar: true,
      desfazer: null,
    };

    beforeEach(() => {
      Object.values(baseApi).forEach(fn => fn.mockReset());
      baseApi.ler.mockResolvedValue({ data: semBase });
    });

    it('shows the line below the name and voice, with the button for who manages', async () => {
      comFase2();
      const wrapper = await montar();
      expect(baseApi.ler).toHaveBeenCalledWith(7);
      expect(no('[data-linha="base"]')).not.toBeNull();
      expect(no('[data-base-atualizar]')).not.toBeNull();
      wrapper.unmount();
    });

    it('opens the before and after drawer from the button', async () => {
      comFase2();
      baseApi.comparar.mockReturnValue(new Promise(() => {}));
      const wrapper = await montar();
      await clicar('[data-base-atualizar]');
      expect(no('[data-comparando]')).not.toBeNull();
      expect(baseApi.comparar).toHaveBeenCalledWith(7, expect.any(AbortSignal));
      wrapper.unmount();
    });

    it('who only views sees the line without the button', async () => {
      comFase2();
      estado.podeGerenciar = false;
      const wrapper = await montar();
      expect(no('[data-linha="base"]')).not.toBeNull();
      expect(no('[data-base-atualizar]')).toBeNull();
      wrapper.unmount();
    });

    it('without the Fase 2 it does not even ask', async () => {
      const wrapper = await montar();
      expect(baseApi.ler).not.toHaveBeenCalled();
      expect(no('[data-linha="base"]')).toBeNull();
      wrapper.unmount();
    });

    it('the quote agent (Lia) has no line', async () => {
      preparar({ agente: bia({ agent_type: 'insurance_quote' }) });
      comFase2();
      const wrapper = await montar();
      expect(baseApi.ler).not.toHaveBeenCalled();
      expect(no('[data-linha="base"]')).toBeNull();
      wrapper.unmount();
    });

    it('a failed read hides the line, with no error', async () => {
      comFase2();
      baseApi.ler.mockRejectedValue(new Error('404'));
      const wrapper = await montar();
      expect(no('[data-linha="base"]')).toBeNull();
      expect(alerta).not.toHaveBeenCalled();
      wrapper.unmount();
    });
  });

  // #3211 (Tarefa 28) — o agente contratado: a gaveta própria (o acesso e os dados da corretora), sem mudar
  // conversando, sem Ferramentas, Versões nem Instruções (a API recusa todas para ele) e com a base só para ler.
  describe('agente contratado (#3211)', () => {
    const ACESSO_OK = {
      seguradora: 'universal',
      login_dica: 'co•••lo',
      estado: 'ok',
      motivo: null,
      conferido_em: '2026-11-25T12:00:00Z',
    };
    const contratada = (acesso = null, extra = {}) =>
      bia({
        agent_type: 'sdr',
        status: 'draft',
        enabled: false,
        channels_count: 0,
        tem_onde_trabalhar: false,
        contratado: {
          modelo: 'seguro_viagem_universal',
          nome_agente: 'Bia',
          nome_corretora: 'Corretora Exemplo',
          sobre_corretora: '',
          acesso,
        },
        ...extra,
      });
    const LIVRE = [{ inbox_id: 2, name: 'Instagram', occupied_by: null }];

    it('opens its own drawer from ?gaveta=contratado, on the access step', async () => {
      preparar({ agente: contratada(), canais: LIVRE });
      const wrapper = await montar({ gaveta: 'contratado' });
      const gaveta = no('[role="dialog"]').textContent;
      expect(gaveta).toContain('CONTRATADOS.ACESSO.TITULO');
      expect(gaveta).toContain('CONTRATADOS.ACESSO.PASSO');
      expect(gaveta).toContain('CONTRATADOS.ACESSO.CRIADA');
      wrapper.unmount();
    });

    it('goes from the checked access to the channel, with step 3 and the free inbox marked', async () => {
      preparar({ agente: contratada(ACESSO_OK), canais: LIVRE });
      const wrapper = await montar({ gaveta: 'contratado' });
      await clicar('[data-ir-para-o-canal]');

      const gaveta = no('[role="dialog"]');
      expect(gaveta.textContent).toContain('ONDE_QUANDO.TITULO');
      expect(no('[data-texto-do-passo]').textContent).toContain(
        'CONTRATADOS.ONDE.PASSO'
      );
      const instagram = [...gaveta.querySelectorAll('[role="radio"]')].find(
        item => item.textContent.includes('Instagram')
      );
      expect(instagram.getAttribute('aria-checked')).toBe('true');
      wrapper.unmount();
    });

    it('takes the page "Escolher canal" of the draft through its own steps', async () => {
      preparar({ agente: contratada(ACESSO_OK), canais: LIVRE });
      const wrapper = await montar();
      await clicar('[data-escolher-canal]');
      expect(no('[data-texto-do-passo]').textContent).toContain(
        'CONTRATADOS.ONDE.PASSO'
      );
      wrapper.unmount();

      preparar({ agente: contratada(), canais: LIVRE });
      const semAcesso = await montar();
      await clicar('[data-escolher-canal]');
      expect(no('[role="dialog"]').textContent).toContain(
        'CONTRATADOS.ACESSO.TITULO'
      );
      semAcesso.unmount();
    });

    it('continues the draft from the hero, on the step where it stopped', async () => {
      preparar({ agente: contratada(), canais: LIVRE });
      const semAcesso = await montar();
      const acao = no('[data-acao-principal]');
      expect(acao.textContent).toContain('CONTRATADOS.PAGINA.CONTINUAR');
      await clicar('[data-acao-principal]');
      expect(no('[role="dialog"]').textContent).toContain(
        'CONTRATADOS.ACESSO.TITULO'
      );
      semAcesso.unmount();

      preparar({ agente: contratada(ACESSO_OK), canais: LIVRE });
      const comAcesso = await montar();
      await clicar('[data-acao-principal]');
      expect(no('[data-texto-do-passo]').textContent).toContain(
        'CONTRATADOS.ONDE.PASSO'
      );
      comAcesso.unmount();
    });

    it('has no Mudar conversando, Tools, versions nor instructions, even for a SuperAdmin', async () => {
      preparar({
        agente: contratada(ACESSO_OK, {
          status: 'active',
          enabled: true,
          channels_count: 1,
          tem_onde_trabalhar: true,
        }),
      });
      store.state.getCurrentUser = { id: 1, type: 'SuperAdmin' };
      const wrapper = await montar();

      expect(no('[data-acao-principal]')).toBeNull();
      expect(no('[data-alterar="jeito"]')).toBeNull();
      expect(no('[data-acesso-do-contratado]')).not.toBeNull();
      await clicar('[data-mais]');
      expect(todos('[role="menuitem"]').map(i => i.dataset.item)).toEqual([
        'foto',
        'excluir',
      ]);
      expect(agentesApi.getTools).not.toHaveBeenCalled();
      expect(faqApi.list).not.toHaveBeenCalled();
      wrapper.unmount();
    });

    it('opens what it knows read-only', async () => {
      preparar({
        agente: contratada(ACESSO_OK, {
          status: 'active',
          enabled: true,
          channels_count: 1,
          tem_onde_trabalhar: true,
        }),
      });
      const wrapper = await montar({ gaveta: 'sabe' });
      expect(no('[role="dialog"]').textContent).toContain('PAGINA.SABE.TITULO');
      expect(no('[data-mandar]')).toBeNull();
      wrapper.unmount();
    });

    // #3505: "Nome e jeito de falar" abre a gaveta do nome, da corretora e do jeito; o horário abre a dele.
    it('opens the name and brokerage drawer from "Nome e jeito de falar"', async () => {
      preparar({
        agente: contratada(ACESSO_OK, {
          status: 'active',
          enabled: true,
          channels_count: 1,
          tem_onde_trabalhar: true,
        }),
      });
      const wrapper = await montar();
      await clicar('[data-alterar="falar"]');
      expect(no('[role="dialog"]').textContent).toContain(
        'PAGINA.BLOCO_JEITO.TITULO'
      );
      expect(no('[data-campo="nome_corretora"]').value).toBe(
        'Corretora Exemplo'
      );
      expect(no('[data-campo="nome_agente"]').value).toBe('Bia');
      wrapper.unmount();
    });

    it('opens the team hours drawer from "Quando passa para a equipe"', async () => {
      preparar({
        agente: contratada(ACESSO_OK, {
          status: 'active',
          enabled: true,
          channels_count: 1,
          tem_onde_trabalhar: true,
        }),
      });
      const wrapper = await montar();
      await clicar('[data-alterar-horario]');
      expect(no('[role="dialog"]').textContent).toContain(
        'CONTRATADOS.HORARIO.ROTULO'
      );
      expect(no('[data-horario-equipe]')).not.toBeNull();
      wrapper.unmount();
    });
  });
});
