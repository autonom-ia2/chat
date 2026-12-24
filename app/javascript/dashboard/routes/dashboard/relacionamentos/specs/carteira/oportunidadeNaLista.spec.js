import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { useRoute, useRouter } from 'vue-router';
import RelacionamentosAPI from 'dashboard/api/relacionamentos';
import SegurosAPI from 'dashboard/api/relacionamentosSeguros';
import { relerNasTelas } from 'dashboard/components/autonomia/guide/contaMudou';
import { useAlert } from 'dashboard/composables';
import ListaPage from '../../pages/ListaPage.vue';
import { daCarteira, erroHttp } from './apoio';

// #4144 — do cartão da aba Seguros até a campanha e os cards do grupo inteiro,
// pela página de verdade e fora da demonstração (o servidor é de mentira).
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/helper/sentryPrivacy', () => ({
  reportarSemDados: vi.fn(),
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', async () => ({
  default: (await import('./apoio')).DialogoFalso,
}));
vi.mock('dashboard/components-next/TeleportWithDirection.vue', async () => ({
  default: (await import('./apoio')).TeleportFalso,
}));
const conta = vi.hoisted(() => ({ carteira_seguros: true }));
vi.mock('dashboard/composables/useAccount', async () => {
  const { ref } = await import('vue');
  return {
    useAccount: () => ({
      isCloudFeatureEnabled: () => false,
      currentAccount: ref(conta),
    }),
  };
});
const pode = vi.hoisted(() => ({ campanha: true, cards: true }));
vi.mock('../../carteira/usePodeCriarCampanha', () => ({
  usePodeCriarCampanha: () => ({ value: pode.campanha }),
}));
vi.mock('../../lista/usePermissoesDaLista', async () => {
  const { ref } = await import('vue');
  return {
    usePermissoesDaLista: () => ({
      podeCriarCards: ref(pode.cards),
      podeEtiquetar: ref(false),
      podeApagar: ref(false),
      podeTrazer: ref(false),
      podeEditar: ref(false),
      podeExportar: ref(false),
    }),
  };
});
vi.mock('../../ficha/usePermissoesDaFicha', () => ({
  usePermissoesDaFicha: () => ({
    podeEditar: { value: false },
    podeExportar: { value: false },
    podeAjustarRenovacoes: { value: false },
  }),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({
    uiSettings: { value: {} },
    updateUISettings: vi.fn(),
  }),
}));
vi.mock('dashboard/api/labels', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/composables/store', async () => {
  const { ref } = await import('vue');
  return { useMapGetter: () => ref(undefined) };
});
vi.mock('vue-router', async () => {
  const { reactive } = await import('vue');
  const rota = reactive({ query: {}, name: 'relationships_home' });
  const ir = destino => {
    if (destino.query && !destino.name) rota.query = destino.query;
  };
  const roteador = { push: vi.fn(ir), replace: vi.fn(ir) };
  return { useRoute: () => rota, useRouter: () => roteador };
});
vi.mock('dashboard/api/relacionamentos', () => ({
  default: {
    pessoas: vi.fn(),
    contagensDePessoas: vi.fn(),
    todasAsPessoas: vi.fn(),
    resumo: vi.fn(),
    opcoesDeFiltro: vi.fn(),
    funis: vi.fn(),
    criarCards: vi.fn(),
    criarPublico: vi.fn(),
  },
}));
vi.mock('dashboard/api/relacionamentosSeguros', () => ({
  default: {
    resumoPorPessoa: vi.fn(),
    lista: vi.fn(),
    contagens: vi.fn(),
    resumo: vi.fn(),
  },
}));

withFullI18n('pt_BR');
vi.setConfig({ testTimeout: 30000 });

const rota = useRoute();
const roteador = useRouter();
const GRUPO = 'auto_sem_residencial';
const NOME = 'Tem auto, não tem residencial';
const FRASE = '2 clientes têm auto e não têm residencial com você.';
const pessoa = (id, name) => ({
  id,
  name,
  phone_number: '+5511910310001',
  contact_type: 'customer',
  last_activity_at: 1700000000,
  additional_attributes: {},
  custom_attributes: {},
  labels: [],
});
const DO_GRUPO = [pessoa(1, 'Ana Exemplo'), pessoa(2, 'Bruno Exemplo')];
const TODOS = [...DO_GRUPO, pessoa(3, 'Carla Exemplo')];

const heroi = daCarteira('heroi-da-oportunidade');
const doGrupo = params =>
  !params.grupo || params.grupo === 'todos' ? TODOS : DO_GRUPO;
const pilulas = w =>
  w.findAll('[data-grupo]').map(item => item.attributes('data-grupo'));
const escolhida = w =>
  w.get('[data-grupo][aria-pressed="true"]').attributes('data-grupo');

let aberta;
const abrir = async (query = { grupo: GRUPO }) => {
  rota.query = query;
  aberta = mount(ListaPage, {
    attachTo: document.body,
    global: { stubs: { transition: true } },
  });
  await vi.dynamicImportSettled();
  await flushPromises();
  return aberta;
};
const tocar = async (w, seletor) => {
  await w.get(seletor).trigger('click');
  await vi.dynamicImportSettled();
  await flushPromises();
};

beforeEach(() => {
  pode.campanha = true;
  pode.cards = true;
  conta.carteira_seguros = true;
  Element.prototype.scrollIntoView = vi.fn();
  const responder = dados => async () => ({ data: dados });
  RelacionamentosAPI.resumo.mockImplementation(
    responder({
      total: 3,
      clientes: 3,
      sumiu_1_a_3_meses: 0,
      empresas: { total: 0, sem_conversa_3_meses: 0 },
    })
  );
  RelacionamentosAPI.contagensDePessoas.mockImplementation(
    responder({ todos: 3, clientes: 3, so_um_seguro: 2 })
  );
  RelacionamentosAPI.pessoas.mockImplementation(async params => ({
    data: { itens: doGrupo(params), total: doGrupo(params).length },
  }));
  RelacionamentosAPI.todasAsPessoas.mockImplementation(async params => ({
    data: { itens: doGrupo(params), total: doGrupo(params).length },
  }));
  RelacionamentosAPI.funis.mockImplementation(
    responder([
      { id: 4, nome: 'Vendas', etapas: [{ id: 5, nome: 'Primeira conversa' }] },
    ])
  );
  RelacionamentosAPI.criarCards.mockImplementation(async ({ pessoa_ids }) => ({
    data: { criados: pessoa_ids.length, de_fora: [] },
  }));
  RelacionamentosAPI.criarPublico.mockImplementation(
    responder({ publico_id: 7, entraram: 2, de_fora: 0 })
  );
  SegurosAPI.resumoPorPessoa.mockImplementation(responder({}));
  SegurosAPI.lista.mockImplementation(
    responder({ itens: [], total: 0, temMais: false })
  );
  SegurosAPI.contagens.mockImplementation(responder({ todos: 5 }));
  SegurosAPI.resumo.mockImplementation(
    responder({
      total: 5,
      vence7: 0,
      oportunidades: [{ id: GRUPO, pessoas: 2 }],
    })
  );
});
afterEach(() => {
  aberta?.unmount();
  aberta = null;
});

describe('do cartão da aba Seguros à lista', () => {
  it('tocar no cartão abre Pessoas só com aquelas pessoas, numa leitura', async () => {
    const w = await abrir({ aba: 'seguros' });
    await vi.waitFor(() =>
      expect(w.find(`[data-oportunidade="${GRUPO}"]`).exists()).toBe(true)
    );
    await tocar(w, `[data-oportunidade="${GRUPO}"]`);

    expect(rota.query).toEqual({ grupo: GRUPO });
    expect(w.get(heroi).text()).toContain(FRASE);
    expect(RelacionamentosAPI.pessoas).toHaveBeenCalledTimes(1);
    expect(RelacionamentosAPI.pessoas.mock.calls[0][0]).toMatchObject({
      grupo: GRUPO,
    });
  });
});

describe('a busca que ficou em Pessoas', () => {
  it('não encolhe o grupo: a lista abre com o número do cartão', async () => {
    const w = await abrir({});
    await w.get('input[type="search"]').setValue('ana');
    await vi.waitFor(() =>
      expect(RelacionamentosAPI.pessoas).toHaveBeenLastCalledWith(
        expect.objectContaining({ busca: 'ana' })
      )
    );
    rota.query = { aba: 'seguros' };
    await vi.dynamicImportSettled();
    await flushPromises();
    RelacionamentosAPI.pessoas.mockClear();
    await tocar(w, `[data-oportunidade="${GRUPO}"]`);

    const pedido = RelacionamentosAPI.pessoas.mock.lastCall[0];
    expect(pedido.grupo).toBe(GRUPO);
    expect(pedido.busca).toBeFalsy();
    expect(w.get(heroi).text()).toContain(FRASE);
  });
});

describe('a lista na oportunidade', () => {
  it('abre pelo endereço, só com o que serve ao grupo', async () => {
    const w = await abrir();

    expect(w.get(heroi).text()).toContain(FRASE);
    expect(w.findAll('h1')).toHaveLength(1);
    expect(pilulas(w)).toEqual([]);
    expect(w.text()).not.toContain('Nova pessoa');
  });

  it('a lista falhou: não anuncia o número antigo nem age por ele', async () => {
    const w = await abrir();
    RelacionamentosAPI.pessoas.mockRejectedValueOnce(erroHttp(500));
    await w.get('input[type="search"]').setValue('ana');
    await vi.waitFor(() =>
      expect(w.find('[data-relacionamentos="erro"]').exists()).toBe(true)
    );

    expect(w.get(heroi).text()).not.toContain('2 clientes');
    expect(
      w.get(daCarteira('criar-campanha')).attributes('disabled')
    ).toBeDefined();
  });

  it('"Voltar para Seguros" volta à aba de onde a pessoa veio', async () => {
    const w = await abrir();
    await tocar(w, '[data-relacionamentos="voltar"]');

    expect(roteador.push).toHaveBeenCalledWith({
      name: 'relationships_home',
      query: { aba: 'seguros' },
    });
  });

  it('o "voltar" do navegador para a lista sem grupo volta para Todos', async () => {
    const w = await abrir();
    rota.query = {};
    await flushPromises();

    expect(escolhida(w)).toBe('todos');
  });

  it('id desconhecido, ou conta sem a carteira, abre a lista de sempre', async () => {
    const desconhecido = await abrir({ grupo: 'do_futuro' });
    expect(escolhida(desconhecido)).toBe('todos');
    desconhecido.unmount();

    conta.carteira_seguros = false;
    const semCarteira = await abrir();
    expect(semCarteira.find(heroi).exists()).toBe(false);
    expect(escolhida(semCarteira)).toBe('todos');
  });
});

describe('Criar campanha', () => {
  const criar = w => tocar(w, daCarteira('criar-campanha'));
  const NOVA = { name: 'campaigns_journey_new', query: { audience: 7 } };

  it('o grupo inteiro vira um Público e a campanha nova abre com ele', async () => {
    const w = await abrir();
    await criar(w);

    expect(RelacionamentosAPI.criarPublico).toHaveBeenCalledWith({
      pessoa_ids: [1, 2],
      nome: NOME,
    });
    expect(roteador.push).toHaveBeenCalledWith(NOVA);
    expect(useAlert).not.toHaveBeenCalled();
  });

  it('diz quantas ficaram de fora e segue para a campanha', async () => {
    RelacionamentosAPI.criarPublico.mockResolvedValue({
      data: { publico_id: 7, entraram: 1, de_fora: 1 },
    });
    await criar(await abrir());

    expect(useAlert).toHaveBeenCalledWith(
      expect.stringContaining('1 pessoa ficou de fora'),
      { duration: 8000 }
    );
    expect(roteador.push).toHaveBeenCalledWith(NOVA);
  });

  it('ninguém pode receber: o botão sai, e volta quando a lista muda', async () => {
    RelacionamentosAPI.criarPublico.mockRejectedValue(
      erroHttp(422, { error: 'ninguem_recebe' })
    );
    const w = await abrir();
    await criar(w);

    expect(w.find(daCarteira('criar-campanha')).exists()).toBe(false);
    expect(w.get(heroi).text()).toContain('Ninguém aqui pode receber campanha');
    expect(document.activeElement).toBe(w.get(`${heroi} h1`).element);
    expect(w.get('[role="status"]').text()).toContain('Crie cards');
    expect(useAlert).not.toHaveBeenCalled();
    expect(roteador.push).not.toHaveBeenCalled();

    rota.query = { grupo: 'residencial_sem_auto' };
    await flushPromises();
    expect(w.find(daCarteira('criar-campanha')).exists()).toBe(true);
  });

  it('ninguém podia receber e alguém ganhou telefone: o botão volta', async () => {
    RelacionamentosAPI.criarPublico.mockRejectedValueOnce(
      erroHttp(422, { error: 'ninguem_recebe' })
    );
    const w = await abrir();
    await criar(w);
    expect(w.find(daCarteira('criar-campanha')).exists()).toBe(false);

    // A lista se relê no lugar, como depois de salvar pelo lápis da linha.
    relerNasTelas(['contacts']);
    await flushPromises();
    expect(w.find(daCarteira('criar-campanha')).exists()).toBe(true);
  });

  it('falhou: avisa, fica na tela e deixa tentar de novo', async () => {
    RelacionamentosAPI.criarPublico.mockRejectedValueOnce(erroHttp(500));
    const w = await abrir();
    await criar(w);
    expect(useAlert).toHaveBeenCalledWith(
      'Não consegui criar a campanha. Tente de novo.',
      { duration: 8000 }
    );

    await criar(w);
    expect(roteador.push).toHaveBeenCalledWith(NOVA);
  });

  it.each([
    ['trocou de grupo', {}],
    ['voltou para Seguros', { aba: 'seguros' }],
  ])('%s durante a espera: não leva a pessoa embora', async (_, query) => {
    let responder;
    RelacionamentosAPI.criarPublico.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const w = await abrir();
    await criar(w);
    rota.query = query;
    await flushPromises();
    responder({ data: { publico_id: 7, entraram: 2, de_fora: 0 } });
    await flushPromises();

    expect(roteador.push).not.toHaveBeenCalled();
  });

  it('sem a permissão, fica só "Criar cards"', async () => {
    pode.campanha = false;
    const w = await abrir();
    expect(w.find(daCarteira('criar-campanha')).exists()).toBe(false);
    expect(w.find(daCarteira('criar-cards-do-grupo')).exists()).toBe(true);
  });
});

describe('Criar cards', () => {
  it('abre o diálogo de sempre com o grupo inteiro, sem marcar ninguém', async () => {
    const w = await abrir();
    await tocar(w, daCarteira('criar-cards-do-grupo'));

    const dialogo = w.findComponent({ name: 'DialogoCriarCards' });
    expect(dialogo.props('pessoas').map(({ id }) => id)).toEqual([1, 2]);
    expect(dialogo.props('paraQuem')).toBe(FRASE);
    expect(w.findAll('input[type="checkbox"]:checked')).toHaveLength(0);
  });
});
