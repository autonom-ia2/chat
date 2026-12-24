import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import LabelsAPI from 'dashboard/api/labels';
import RelacionamentosAPI from 'dashboard/api/relacionamentos';
import ContactAPI from 'dashboard/api/contacts';
import { contextoAtual } from 'dashboard/composables/useContextoDaTela';
import { relerNasTelas } from 'dashboard/components/autonomia/guide/contaMudou';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import ListaPage from '../../pages/ListaPage.vue';

// A lista de Relacionamentos fora da demonstração (#2894): lê do servidor pelo
// cliente de API, esconde Empresas de quem não tem a chave `companies` e mostra
// o erro com "Tentar de novo" quando o servidor recusa. Quem não pode ver (401
// ou 403) lê que não tem acesso, sem botão de tentar. As ações em grupo
// escrevem no servidor, somem para quem não tem a permissão e recarregam a
// lista depois. O que ainda só simula ("Conversar" da linha e "Mandar mensagem"
// da barra) não aparece aqui (#2970).
const flagsLigadas = vi.hoisted(() => new Set());
const pode = vi.hoisted(() => ({
  criarCards: true,
  etiquetar: true,
  apagar: true,
  trazer: true,
  editar: true,
  exportar: true,
}));
// #3062 — a ordem guardada nas preferências do usuário (a mesma chave da lista
// de contatos de hoje).
const preferencias = vi.hoisted(() => ({
  valores: {},
  gravar: vi.fn(),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({
    uiSettings: {
      get value() {
        return preferencias.valores;
      },
    },
    updateUISettings: preferencias.gravar,
  }),
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
// #3062 — "Baixar planilha" diz para qual e-mail vai antes de pedir: o de quem
// está no painel.
vi.mock('dashboard/composables/store', async () => {
  const { ref } = await import('vue');
  return {
    useMapGetter: chave =>
      ref(
        chave === 'getCurrentUser'
          ? { email: 'voce@exemplo.com.br' }
          : undefined
      ),
  };
});
// A conta destes testes não tem a carteira de seguros (a aba e o bloco Seguros
// têm teste próprio em specs/carteira). Quem diz isso é a conta que o servidor
// manda, pelo caminho de verdade: nada aqui troca `useContaDeSeguros`. A peça
// da carteira só é baixada quando aparece na tela: aqui não pode ser, e o
// `afterEach` confere.
const carteira = vi.hoisted(() => ({ pecasBaixadas: [] }));
vi.mock('../../components/carteira/ListaDeSeguros.vue', () => {
  carteira.pecasBaixadas = [...carteira.pecasBaixadas, 'ListaDeSeguros'];
  return { default: { render: () => null } };
});
vi.mock('dashboard/components-next/dialog/Dialog.vue', async () => ({
  default: (await import('./dialogoFalso')).DialogoFalso,
}));
vi.mock('dashboard/components-next/TeleportWithDirection.vue', async () => ({
  default: (await import('./teleportFalso')).TeleportFalso,
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    isCloudFeatureEnabled: flag => flagsLigadas.has(flag),
    currentAccount: { value: { carteira_seguros: false } },
  }),
}));
vi.mock('../../lista/usePermissoesDaLista', () => ({
  usePermissoesDaLista: () => ({
    podeCriarCards: {
      get value() {
        return pode.criarCards;
      },
    },
    podeEtiquetar: {
      get value() {
        return pode.etiquetar;
      },
    },
    podeApagar: {
      get value() {
        return pode.apagar;
      },
    },
    podeTrazer: {
      get value() {
        return pode.trazer;
      },
    },
    podeEditar: {
      get value() {
        return pode.editar;
      },
    },
    podeExportar: {
      get value() {
        return pode.exportar;
      },
    },
  }),
}));
vi.mock('dashboard/api/labels', () => ({ default: { get: vi.fn() } }));
vi.mock('vue-router', async () => {
  const { reactive } = await import('vue');
  const rota = reactive({ query: {}, name: 'relationships_home' });
  const roteador = {
    push: vi.fn(destino => {
      if (destino.query) rota.query = destino.query;
    }),
  };
  return { useRoute: () => rota, useRouter: () => roteador };
});
vi.mock('dashboard/api/relacionamentos', () => ({
  default: {
    pessoas: vi.fn(),
    contagensDePessoas: vi.fn(),
    todasAsPessoas: vi.fn(),
    empresas: vi.fn(),
    contagensDeEmpresas: vi.fn(),
    resumo: vi.fn(),
    opcoesDeFiltro: vi.fn(),
    funis: vi.fn(),
    criarCards: vi.fn(),
    aplicarEtiqueta: vi.fn(),
    tirarEtiqueta: vi.fn(),
    exportarPessoas: vi.fn(),
    apagar: vi.fn(),
  },
}));
vi.mock('dashboard/api/contacts', () => ({
  default: { create: vi.fn(), update: vi.fn() },
}));

withFullI18n('pt_BR');
vi.setConfig({ testTimeout: 30000 });

const rota = useRoute();
const roteador = useRouter();
const marca = nome => `[data-relacionamentos="${nome}"]`;

const ANA = {
  id: 1,
  name: 'Ana Albuquerino',
  email: 'ana.albuquerino@exemplo.com.br',
  phone_number: '+5511910310001',
  thumbnail: '',
  blocked: false,
  contact_type: 'customer',
  customer_since: 1700000000,
  last_activity_at: 1700000000,
  created_at: 1690000000,
  additional_attributes: { city: 'Campinas', company_name: 'Padaria Bom Dia' },
  custom_attributes: {},
  labels: ['feira'],
  opted_out_at: null,
  opt_out_source: null,
};
const PADARIA = {
  id: 9,
  name: 'Padaria Bom Dia',
  domain: 'padaria-bom-dia.exemplo.com.br',
  cnpj: null,
  created_at: 1690000000,
  contacts_count: 3,
  customers_count: 1,
  last_activity_at: 1700000000,
};
const RESPOSTAS = {
  resumo: {
    total: 1,
    clientes: 1,
    sumiu_1_a_3_meses: 0,
    empresas: { total: 1, sem_conversa_3_meses: 0 },
  },
  contagensDePessoas: { todos: 1, clientes: 1 },
  pessoas: { itens: [ANA], total: 1, tem_mais: false },
  contagensDeEmpresas: { todas: 1, com_clientes: 1 },
  empresas: { itens: [PADARIA], total: 1, tem_mais: false },
};
const erroHttp = status =>
  Object.assign(new Error(`Request failed with status code ${status}`), {
    response: { status, data: { error: 'pedido recusado' } },
  });

const servidorResponde = () =>
  Object.entries(RESPOSTAS).forEach(([metodo, data]) =>
    RelacionamentosAPI[metodo].mockResolvedValue({ data })
  );

let aberta;
const abrir = async ({ query = {} } = {}) => {
  rota.name = 'relationships_home';
  rota.query = query;
  aberta = mount(ListaPage, {
    attachTo: document.body,
    global: { stubs: { transition: true } },
  });
  await flushPromises();
  return aberta;
};

const paramsDe = metodo =>
  RelacionamentosAPI[metodo].mock.calls.map(([params]) => params);
const comFiltros = params =>
  Object.keys(params).some(chave => chave.startsWith('filtros'));

beforeEach(() => {
  flagsLigadas.clear();
  pode.criarCards = true;
  pode.etiquetar = true;
  pode.apagar = true;
  pode.trazer = true;
  pode.editar = true;
  pode.exportar = true;
  preferencias.valores = {};
  servidorResponde();
});

afterEach(() => {
  aberta?.unmount();
  aberta = null;
  vi.resetAllMocks();
  expect(carteira.pecasBaixadas).toEqual([]);
});

describe('com os dados do servidor', () => {
  it('mostra as pessoas que o servidor devolveu', async () => {
    const w = await abrir();
    expect(w.find(marca('erro')).exists()).toBe(false);
    expect(w.findAll(marca('linha'))).toHaveLength(1);
    expect(w.get(marca('linha')).text()).toContain('Ana Albuquerino');
    expect(RelacionamentosAPI.resumo).toHaveBeenCalledTimes(1);
    expect(paramsDe('contagensDePessoas')).toEqual([{}]);
    expect(paramsDe('pessoas')).toEqual([
      { grupo: 'todos', ordem: 'ultima_conversa', pagina: 1 },
    ]);
  });
});

describe('aba Empresas e a chave `companies`', () => {
  it('sem a chave a aba some e a tela não pede empresas', async () => {
    const w = await abrir();
    expect(w.find(marca('aba-empresas')).exists()).toBe(false);
    expect(w.find('[role="tablist"]').exists()).toBe(false);
    expect(w.find('[role="tabpanel"]').exists()).toBe(false);
    expect(RelacionamentosAPI.empresas).not.toHaveBeenCalled();
    expect(RelacionamentosAPI.contagensDeEmpresas).not.toHaveBeenCalled();
  });

  it('sem a chave, `?aba=empresas` na URL abre Pessoas', async () => {
    const w = await abrir({ query: { aba: 'empresas' } });
    expect(w.get(marca('linha')).text()).toContain('Ana Albuquerino');
    expect(RelacionamentosAPI.pessoas).toHaveBeenCalledTimes(1);
    expect(RelacionamentosAPI.empresas).not.toHaveBeenCalled();
    expect(RelacionamentosAPI.contagensDeEmpresas).not.toHaveBeenCalled();
  });

  it('com a chave a aba aparece e pede empresas sem filtros', async () => {
    flagsLigadas.add(FEATURE_FLAGS.COMPANIES);
    const w = await abrir();
    expect(w.get('[role="tabpanel"]').attributes('aria-labelledby')).toBe(
      w.get(marca('aba-pessoas')).attributes('id')
    );
    await w.get(marca('aba-empresas')).trigger('click');
    await flushPromises();
    expect(roteador.push).toHaveBeenCalledWith({ query: { aba: 'empresas' } });
    expect(w.get(marca('linha')).text()).toContain('Padaria Bom Dia');
    expect(paramsDe('empresas')).toEqual([
      { grupo: 'todas', ordem: 'ultima_conversa', pagina: 1 },
    ]);
    expect(paramsDe('contagensDeEmpresas')).toEqual([{}]);
    expect(
      [...paramsDe('empresas'), ...paramsDe('contagensDeEmpresas')].some(
        comFiltros
      )
    ).toBe(false);
  });
});

describe('conta sem a carteira de seguros', () => {
  it('não ganha a aba Seguros', async () => {
    flagsLigadas.add(FEATURE_FLAGS.COMPANIES);
    const w = await abrir();
    expect(w.findAll('[role="tab"]').map(aba => aba.text())).toEqual([
      'Pessoas',
      'Empresas',
    ]);
    expect(w.find(marca('aba-seguros')).exists()).toBe(false);
  });

  it('`?aba=seguros` na URL abre Pessoas, sem nada da carteira', async () => {
    const w = await abrir({ query: { aba: 'seguros' } });
    expect(w.get(marca('linha')).text()).toContain('Ana Albuquerino');
    expect(w.find('[data-carteira]').exists()).toBe(false);
    expect(RelacionamentosAPI.pessoas).toHaveBeenCalledTimes(1);
  });
});

describe('erro do servidor', () => {
  it('500 no resumo mostra o erro, e "Tentar de novo" pede outra vez', async () => {
    RelacionamentosAPI.resumo.mockRejectedValueOnce(erroHttp(500));
    const w = await abrir();
    expect(w.get(marca('erro')).attributes('role')).toBe('alert');
    expect(w.get(marca('erro')).text()).toContain(
      'Não consegui mostrar as pessoas.'
    );
    expect(w.find(marca('linha')).exists()).toBe(false);

    await w.get(`${marca('erro')} button`).trigger('click');
    await flushPromises();
    expect(RelacionamentosAPI.resumo).toHaveBeenCalledTimes(2);
    expect(w.find(marca('erro')).exists()).toBe(false);
    expect(w.get(marca('linha')).text()).toContain('Ana Albuquerino');
  });

  it('422 na lista de pessoas mostra o erro, com "Tentar de novo", no lugar da lista', async () => {
    RelacionamentosAPI.pessoas.mockRejectedValue(erroHttp(422));
    const w = await abrir();
    expect(w.get(marca('erro')).text()).toContain(
      'Não consegui mostrar as pessoas.'
    );
    expect(w.get(`${marca('erro')} button`).text()).toBe('Tentar de novo');
    expect(w.find(marca('sem-acesso')).exists()).toBe(false);
    expect(w.find(marca('linha')).exists()).toBe(false);
  });
});

describe('sem acesso (401 ou 403)', () => {
  const SEM_ACESSO_A_PESSOAS =
    'Você não tem acesso a estas pessoas. Peça a quem administra a conta.';
  const SEM_ACESSO_A_EMPRESAS =
    'Você não tem acesso a estas empresas. Peça a quem administra a conta.';
  const recusar = (status, metodos) =>
    metodos.forEach(metodo =>
      RelacionamentosAPI[metodo].mockRejectedValue(erroHttp(status))
    );
  // O estado único: a frase, e nada que ofereça tentar ou buscar no vazio.
  const soDizQueNaoTemAcesso = (w, frase) => {
    expect(w.findAll(marca('sem-acesso'))).toHaveLength(1);
    expect(w.get(marca('sem-acesso')).attributes('role')).toBe('alert');
    expect(w.get(marca('sem-acesso')).text()).toBe(frase);
    expect(w.find(`${marca('sem-acesso')} button`).exists()).toBe(false);
    expect(w.find(marca('erro')).exists()).toBe(false);
    expect(w.text()).not.toContain('Tentar de novo');
    expect(w.find(marca('busca')).exists()).toBe(false);
    expect(w.find(marca('mais-filtros')).exists()).toBe(false);
    expect(w.find('[data-grupo]').exists()).toBe(false);
    expect(w.find(marca('linha')).exists()).toBe(false);
  };

  it.each([401, 403])(
    '%i em todas as leituras de pessoas: a tela só diz que a pessoa não tem acesso',
    async status => {
      recusar(status, ['resumo', 'contagensDePessoas', 'pessoas']);
      const w = await abrir();
      soDizQueNaoTemAcesso(w, SEM_ACESSO_A_PESSOAS);
    }
  );

  it('403 só na lista de pessoas: o mesmo estado, no lugar da busca e da lista', async () => {
    recusar(403, ['pessoas']);
    const w = await abrir();
    soDizQueNaoTemAcesso(w, SEM_ACESSO_A_PESSOAS);
  });

  it.each(['resumo', 'contagensDePessoas'])(
    '403 só em %s não vira um segundo erro com botão',
    async metodo => {
      recusar(403, [metodo]);
      const w = await abrir();
      soDizQueNaoTemAcesso(w, SEM_ACESSO_A_PESSOAS);
    }
  );

  it('403 em empresas: a aba Empresas diz a frase dela, e Pessoas continua abrindo', async () => {
    flagsLigadas.add(FEATURE_FLAGS.COMPANIES);
    recusar(403, ['empresas', 'contagensDeEmpresas']);
    const w = await abrir({ query: { aba: 'empresas' } });
    soDizQueNaoTemAcesso(w, SEM_ACESSO_A_EMPRESAS);

    await w.get(marca('aba-pessoas')).trigger('click');
    await flushPromises();
    expect(w.find(marca('sem-acesso')).exists()).toBe(false);
    expect(w.get(marca('linha')).text()).toContain('Ana Albuquerino');
  });

  it('403 nas opções de "Mais filtros": o aviso diz que não tem acesso, sem mandar tentar de novo', async () => {
    RelacionamentosAPI.opcoesDeFiltro.mockRejectedValue(erroHttp(403));
    const w = await abrir();
    await w.get(marca('mais-filtros')).trigger('click');
    await flushPromises();
    expect(useAlert).toHaveBeenCalledTimes(1);
    expect(useAlert).toHaveBeenCalledWith(SEM_ACESSO_A_PESSOAS);
  });

  it('500 nas opções de "Mais filtros" continua com o aviso de sempre', async () => {
    RelacionamentosAPI.opcoesDeFiltro.mockRejectedValue(erroHttp(500));
    const w = await abrir();
    await w.get(marca('mais-filtros')).trigger('click');
    await flushPromises();
    expect(useAlert).toHaveBeenCalledWith(
      'Não consegui carregar. Tente de novo.'
    );
  });
});

describe('"Mais filtros": o filtro do cartão fidelidade', () => {
  // #3100 — o cartão da pessoa segue o contato (D1): o filtro do cartão
  // fidelidade não pede chave de Fidelidade, só o cartão na conta.
  it.each([
    [true, true],
    [false, false],
  ])(
    'com cartão na conta = %s, "Mais filtros" mostra o filtro do cartão: %s',
    async (temCartao, mostra) => {
      RelacionamentosAPI.opcoesDeFiltro.mockResolvedValue({
        data: {
          empresas: [],
          etiquetas: [],
          cidades: [],
          fidelidade: temCartao,
        },
      });
      const w = await abrir();
      await w.get(marca('mais-filtros')).trigger('click');
      await flushPromises();
      const rotulos = [
        ...document.querySelectorAll(
          '[data-relacionamentos="gaveta-filtros"] label'
        ),
      ].map(rotulo => rotulo.textContent.trim());
      expect(rotulos.includes('Cartão fidelidade')).toBe(mostra);
    }
  );
});

describe('ações em grupo: quem vê o quê', () => {
  const marcarAna = async w => {
    await w.get(`${marca('marcar')} input`).setValue(true);
  };

  it('com as permissões, a barra tem Criar cards e o menu tem Apagar', async () => {
    const w = await abrir();
    await marcarAna(w);
    expect(w.find(marca('criar-cards')).exists()).toBe(true);
    expect(w.find('[data-acao="apagar"]').exists()).toBe(true);
  });

  it('quem não pode ver o CRM não vê "Criar cards"', async () => {
    pode.criarCards = false;
    const w = await abrir();
    await marcarAna(w);
    expect(w.find(marca('criar-cards')).exists()).toBe(false);
    expect(w.find('[data-acao="criarCards"]').exists()).toBe(false);
    expect(w.find(marca('etiqueta')).exists()).toBe(true);
  });

  it('quem não pode editar contato não vê "Etiqueta"', async () => {
    pode.etiquetar = false;
    const w = await abrir();
    await marcarAna(w);
    expect(w.find(marca('etiqueta')).exists()).toBe(false);
    expect(w.find('[data-acao="etiqueta"]').exists()).toBe(false);
    expect(w.find(marca('criar-cards')).exists()).toBe(true);
  });

  // #2970 — sem ação em grupo para fazer, marcar não leva a nada.
  it('sem nenhuma das três, a lista não tem caixa de marcar nem barra, e o nome ainda abre a ficha', async () => {
    pode.criarCards = false;
    pode.etiquetar = false;
    pode.apagar = false;
    const w = await abrir();
    expect(w.findAll(marca('linha'))).toHaveLength(1);
    expect(w.find(marca('marcar')).exists()).toBe(false);
    expect(w.find(marca('barra')).exists()).toBe(false);
    expect(w.text()).not.toContain('Marcar todas');
    await w.get(`${marca('linha')} button`).trigger('click');
    expect(roteador.push).toHaveBeenCalledWith({
      name: 'relacionamentos_pessoa',
      params: { contactId: 1 },
    });
  });

  it.each(['criarCards', 'etiquetar', 'apagar'])(
    'só com %s, a caixa de marcar continua',
    async unica => {
      pode.criarCards = unica === 'criarCards';
      pode.etiquetar = unica === 'etiquetar';
      pode.apagar = unica === 'apagar';
      const w = await abrir();
      await marcarAna(w);
      expect(w.find(marca('barra')).exists()).toBe(true);
    }
  );

  it('quem não pode apagar contato não vê "Apagar"', async () => {
    pode.apagar = false;
    const w = await abrir();
    await marcarAna(w);
    expect(w.find('[data-acao="apagar"]').exists()).toBe(false);
    expect(w.find(marca('criar-cards')).exists()).toBe(true);
  });
});

// #2970 — "recurso que não existe é invisível": fora da demonstração, a
// conversa pela linha e a mensagem em grupo ainda não são de verdade.
describe('o que ainda só simula não aparece', () => {
  it('a linha não tem "Conversar": só a caixa de marcar, o nome e o lápis de editar', async () => {
    const w = await abrir();
    const linha = w.get(marca('linha'));
    expect(linha.text()).not.toContain('Conversar');
    expect(
      linha.find('button[aria-label="Conversar com Ana Albuquerino"]').exists()
    ).toBe(false);
    expect(linha.findAll('button')).toHaveLength(2);
    expect(linha.get(marca('editar')).attributes('aria-label')).toBe(
      'Alterar informações de Ana Albuquerino'
    );
    expect(linha.find(marca('marcar')).exists()).toBe(true);
  });

  it('a barra não tem "Mandar mensagem" e não fala de quem recebe', async () => {
    RelacionamentosAPI.pessoas.mockResolvedValue({
      data: {
        itens: [{ ...ANA, opted_out_at: 1700000000 }],
        total: 1,
        tem_mais: false,
      },
    });
    const w = await abrir();
    await w.get(`${marca('marcar')} input`).setValue(true);
    expect(w.find(marca('mandar-mensagem')).exists()).toBe(false);
    expect(w.get(marca('barra')).text()).not.toContain('Mandar mensagem');
    expect(w.get(`${marca('barra')} p`).text()).toBe('1 marcada');
    expect(w.find(marca('criar-cards')).exists()).toBe(true);
    expect(w.find(marca('etiqueta')).exists()).toBe(true);
    expect(w.find('[data-acao="apagar"]').exists()).toBe(true);
    expect(useAlert).not.toHaveBeenCalled();
  });
});

describe('ações em grupo: escrevem no servidor e a lista recarrega', () => {
  const leituras = () =>
    ['resumo', 'contagensDePessoas', 'pessoas'].map(
      metodo => RelacionamentosAPI[metodo].mock.calls.length
    );
  const marcarAna = async w => {
    await w.get(`${marca('marcar')} input`).setValue(true);
  };
  const abrirApagar = async w => {
    await w.get(marca('mais-acoes')).trigger('click');
    await w.get('[data-acao="apagar"]').trigger('click');
  };

  it('com gente marcada, o que o Guia mudou espera a pessoa desmarcar (#4084)', async () => {
    const w = await abrir();
    await marcarAna(w);
    relerNasTelas(['contacts/:id']);
    await flushPromises();
    expect(leituras()).toEqual([1, 1, 1]);
    expect(w.find(marca('barra')).exists()).toBe(true);

    await w.get(`${marca('marcar')} input`).setValue(false);
    await flushPromises();
    expect(leituras()).toEqual([2, 2, 2]);
  });

  it('apagar: manda os ids, avisa, recarrega lista, contagens e resumo e desmarca quem saiu', async () => {
    RelacionamentosAPI.apagar.mockResolvedValue({
      data: { apagadas: 1, de_fora: [] },
    });
    const w = await abrir();
    await marcarAna(w);
    await abrirApagar(w);
    await w.get('[data-confirmar]').trigger('click');
    await flushPromises();
    expect(RelacionamentosAPI.apagar).toHaveBeenCalledWith({ pessoa_ids: [1] });
    expect(useAlert).toHaveBeenCalledWith('1 pessoa apagada.');
    expect(leituras()).toEqual([2, 2, 2]);
    expect(w.find(marca('barra')).exists()).toBe(false);
  });

  it('etiquetar: lê as etiquetas da conta, manda as escolhidas e recarrega', async () => {
    LabelsAPI.get.mockResolvedValue({
      data: { payload: [{ title: 'feira', color: '#1F6FEB' }] },
    });
    RelacionamentosAPI.aplicarEtiqueta.mockResolvedValue({
      data: { aplicadas: 1, de_fora: [] },
    });
    const w = await abrir();
    await marcarAna(w);
    await w.get(marca('etiqueta')).trigger('click');
    await flushPromises();
    await w.get('[data-etiqueta="feira"] input').setValue(true);
    await w.get('[data-confirmar]').trigger('click');
    await flushPromises();
    expect(RelacionamentosAPI.aplicarEtiqueta).toHaveBeenCalledWith({
      pessoa_ids: [1],
      etiquetas: ['feira'],
    });
    expect(leituras()).toEqual([2, 2, 2]);
    expect(w.find(marca('barra')).exists()).toBe(false);
  });

  it('criar cards: lê os funis do servidor e manda funil e etapa escolhidos', async () => {
    RelacionamentosAPI.funis.mockResolvedValue({
      data: [{ id: 3, nome: 'Vendas', etapas: [{ id: 4, nome: 'Novo' }] }],
    });
    RelacionamentosAPI.criarCards.mockResolvedValue({
      data: {
        criados: 0,
        de_fora: [{ id: 1, nome: 'Ana Albuquerino', motivo: 'ja_tem_card' }],
      },
    });
    const w = await abrir();
    await marcarAna(w);
    await w.get(marca('criar-cards')).trigger('click');
    await flushPromises();
    await w.get('[data-confirmar]').trigger('click');
    await flushPromises();
    expect(RelacionamentosAPI.criarCards).toHaveBeenCalledWith({
      pessoa_ids: [1],
      funil_id: 3,
      etapa_id: 4,
    });
    expect(w.get(marca('dialogo-cards')).text()).toContain(
      'Ana Albuquerino · Já tem card aberto neste funil'
    );
  });

  it('criar cards sem nenhum funil: diz que não há funil e "Abrir o CRM" leva ao CRM do menu', async () => {
    RelacionamentosAPI.funis.mockResolvedValue({ data: [] });
    const w = await abrir();
    await marcarAna(w);
    await w.get(marca('criar-cards')).trigger('click');
    await flushPromises();
    expect(w.get(marca('sem-funil')).text()).toBe(
      'Você ainda não tem um funil para receber os cards.'
    );
    await w.get('[data-confirmar]').trigger('click');
    await flushPromises();
    expect(roteador.push).toHaveBeenCalledWith({ name: 'crm_kanban_index' });
    expect(RelacionamentosAPI.criarCards).not.toHaveBeenCalled();
    expect(w.find(marca('barra')).exists()).toBe(true);
  });

  it('apagar que para no meio: "Fechar" recarrega e deixa marcado só quem ainda falta', async () => {
    const muitas = Array.from({ length: 60 }, (_, i) => ({
      ...ANA,
      id: i + 1,
      name: `Pessoa ${i + 1}`,
    }));
    RelacionamentosAPI.pessoas.mockResolvedValue({
      data: { itens: muitas.slice(0, 25), total: 60, tem_mais: true },
    });
    RelacionamentosAPI.todasAsPessoas.mockResolvedValue({
      data: { itens: muitas, total: 60 },
    });
    RelacionamentosAPI.apagar
      .mockResolvedValueOnce({ data: { apagadas: 50, de_fora: [] } })
      .mockRejectedValueOnce(erroHttp(500));
    const w = await abrir();
    await marcarAna(w);
    await w
      .findAll('button')
      .find(b => b.text().startsWith('Marcar todas'))
      .trigger('click');
    await flushPromises();
    await abrirApagar(w);
    await w.get('[data-confirmar]').trigger('click');
    await flushPromises();
    expect(RelacionamentosAPI.apagar).toHaveBeenCalledTimes(2);
    expect(w.get(marca('dialogo-apagar')).text()).toContain(
      '50 pessoas apagadas.'
    );
    expect(w.get(marca('ainda-nao')).text()).toBe(
      '10 ainda não. Deu erro no meio do caminho.'
    );
    const antes = leituras();
    await w.get('[data-cancelar]').trigger('click');
    await flushPromises();
    expect(leituras()).toEqual(antes.map(vezes => vezes + 1));
    expect(w.get(`${marca('barra')} p`).text()).toBe('10 marcadas');
  });
});

// #2896 — "Trazer minha lista" é de quem pode importar contato.
describe('Trazer minha lista: quem vê', () => {
  it('quem pode vê o atalho no herói, e ele leva à tela de trazer', async () => {
    const w = await abrir();
    await w.get(marca('heroi-trazer')).trigger('click');
    expect(roteador.push).toHaveBeenCalledWith({
      name: 'relacionamentos_trazer',
    });
  });

  it('quem não pode não vê o atalho', async () => {
    pode.trazer = false;
    const w = await abrir();
    expect(w.find(marca('heroi-trazer')).exists()).toBe(false);
    expect(
      w.findAll('button').filter(b => b.text() === 'Trazer minha lista')
    ).toHaveLength(0);
    expect(w.get(marca('linha')).text()).toContain('Ana Albuquerino');
  });

  it('quem não pode, na conta vazia, não vê o botão principal de trazer', async () => {
    pode.trazer = false;
    RelacionamentosAPI.resumo.mockResolvedValue({
      data: { ...RESPOSTAS.resumo, total: 0, clientes: 0 },
    });
    const w = await abrir();
    expect(w.find(marca('heroi-acao')).exists()).toBe(false);
    expect(
      w.findAll('button').filter(b => b.text() === 'Trazer minha lista')
    ).toHaveLength(0);
  });
});

// #3062 — o que a lista de contatos de hoje fazia e a lista nova passa a fazer
// de verdade, fora da demonstração.
describe('paridade com a lista de contatos de hoje', () => {
  const gaveta = '[data-relacionamentos="gaveta-da-pessoa"]';
  const recusa = atributos =>
    Object.assign(new Error('Request failed with status code 422'), {
      response: { status: 422, data: { attributes: atributos } },
    });

  it('"Nova pessoa" abre a gaveta vazia, cria pelo contato, avisa e abre a ficha nova', async () => {
    ContactAPI.create.mockResolvedValue({
      data: { payload: { contact: { id: 77, name: 'Bia Souza' } } },
    });
    const w = await abrir();
    await w.get(marca('nova-pessoa')).trigger('click');
    expect(w.get(gaveta).text()).toContain('Nova pessoa');
    await w.get(`${gaveta} [data-foco]`).setValue('Bia Souza');
    await w.get(marca('salvar-informacoes')).trigger('click');
    await flushPromises();
    expect(ContactAPI.create).toHaveBeenCalledWith({
      name: 'Bia Souza',
      email: null,
      phone_number: null,
      additional_attributes: { social_profiles: {} },
      custom_attributes: {},
    });
    expect(useAlert).toHaveBeenCalledWith('Bia Souza está na sua lista.');
    expect(roteador.push).toHaveBeenCalledWith({
      name: 'relacionamentos_pessoa',
      params: { contactId: 77 },
    });
    expect(w.find(`${gaveta} [data-foco]`).exists()).toBe(false);
  });

  // #3062 (diretor de arte) — fechar com algo escrito pergunta antes.
  it('fechar a gaveta com algo escrito pergunta "Sair sem salvar?"; sem nada, fecha direto', async () => {
    const w = await abrir();
    const fecharPeloX = () =>
      w.get(`${gaveta} [aria-label="Fechar"]`).trigger('click');
    const pergunta = '[data-carteira="sair-sem-salvar"]';
    await w.get(marca('nova-pessoa')).trigger('click');
    await fecharPeloX();
    expect(w.find(`${gaveta} [data-foco]`).exists()).toBe(false);
    expect(w.find(pergunta).exists()).toBe(false);

    await w.get(marca('nova-pessoa')).trigger('click');
    await w.get(`${gaveta} [data-foco]`).setValue('Bia');
    await fecharPeloX();
    expect(w.get(pergunta).text()).toContain('Sair sem salvar?');
    expect(w.get('[data-carteira="dialogo-voltar"]').text()).toBe(
      'Continuar escrevendo'
    );
    // "Continuar escrevendo" não cabe ao lado: um botão embaixo do outro.
    expect(
      w.get('[data-carteira="dialogo-voltar"]').element.parentElement.classList
    ).toContain('flex-col');
    await w.get('[data-carteira="dialogo-voltar"]').trigger('click');
    expect(w.get(`${gaveta} [data-foco]`).element.value).toBe('Bia');

    await w.get(`${gaveta} [data-foco]`).trigger('keydown', { key: 'Escape' });
    expect(w.find(pergunta).exists()).toBe(true);
    await w.get(`[data-rodape-proprio]`).trigger('submit');
    expect(w.find(`${gaveta} [data-foco]`).exists()).toBe(false);
    expect(ContactAPI.create).not.toHaveBeenCalled();
  });

  it('e-mail repetido: a gaveta fica aberta e diz embaixo do campo, sem aviso geral', async () => {
    ContactAPI.create.mockRejectedValue(recusa(['email']));
    const w = await abrir();
    await w.get(marca('nova-pessoa')).trigger('click');
    await w.get(`${gaveta} [data-foco]`).setValue('Bia Souza');
    await w.get(`${gaveta} input[type="email"]`).setValue('ana@exemplo.com');
    await w.get(marca('salvar-informacoes')).trigger('click');
    await flushPromises();
    const repetido =
      'Este e-mail já está na ficha de outra pessoa. Procure esse e-mail na busca da lista ou apague o e-mail daqui.';
    expect(w.get(gaveta).text()).toContain(repetido);
    expect(useAlert).not.toHaveBeenCalled();
    await w.get(`${gaveta} input[type="email"]`).setValue('bia@exemplo.com');
    expect(w.get(gaveta).text()).not.toContain(repetido);
  });

  it('quem não pode editar contato não vê "Nova pessoa" nem o lápis da linha', async () => {
    pode.editar = false;
    const w = await abrir();
    expect(w.find(marca('nova-pessoa')).exists()).toBe(false);
    expect(w.find(marca('editar')).exists()).toBe(false);
    expect(w.find(gaveta).exists()).toBe(false);
  });

  it('o lápis da linha abre a gaveta com a pessoa, salva pelo contato e atualiza a lista', async () => {
    ContactAPI.update.mockResolvedValue({ data: { payload: {} } });
    const w = await abrir();
    await w.get(marca('editar')).trigger('click');
    expect(w.get(gaveta).text()).toContain(
      'Alterar informações de Ana Albuquerino'
    );
    expect(w.get(`${gaveta} [data-foco]`).element.value).toBe(
      'Ana Albuquerino'
    );
    await w.get(`${gaveta} [data-foco]`).setValue('Ana Maria Albuquerino');
    await w.get(marca('salvar-informacoes')).trigger('click');
    await flushPromises();
    expect(ContactAPI.update).toHaveBeenCalledWith(
      1,
      expect.objectContaining({ name: 'Ana Maria Albuquerino' })
    );
    expect(useAlert).toHaveBeenCalledWith(
      'Informações de Ana Maria Albuquerino salvas.'
    );
    expect(RelacionamentosAPI.pessoas).toHaveBeenCalledTimes(2);
  });

  it('"Baixar planilha" diz qual lista vai e para qual e-mail, e manda a consulta da tela, sem a página', async () => {
    RelacionamentosAPI.exportarPessoas.mockResolvedValue({
      data: { email: 'voce@exemplo.com.br', espera: 300 },
    });
    const w = await abrir();
    await w.get('[data-grupo="clientes"]').trigger('click');
    await w.get(marca('busca')).setValue('ana');
    await new Promise(resolve => {
      setTimeout(resolve, 350);
    });
    await flushPromises();
    await w.get(marca('baixar-planilha')).trigger('click');
    expect(w.text()).toContain('Receber esta lista em planilha');
    expect(w.text()).toContain(
      'Vou montar uma planilha com 1 pessoa e mandar o link para voce@exemplo.com.br.'
    );
    expect(w.get(marca('dialogo-planilha')).text()).toContain(
      'Lista: Clientes · busca “ana”'
    );
    await w.get(marca('mandar-planilha')).trigger('click');
    await flushPromises();
    expect(RelacionamentosAPI.exportarPessoas).toHaveBeenCalledWith({
      grupo: 'clientes',
      busca: 'ana',
      ordem: 'ultima_conversa',
    });
    expect(useAlert).toHaveBeenCalledWith(
      'Pronto. A planilha chega em voce@exemplo.com.br em alguns minutos.'
    );
    expect(w.find(marca('dialogo-planilha')).exists()).toBe(false);
    // Pedida há pouco: o botão fica desligado e o diálogo diz por quê.
    await w.get(marca('baixar-planilha')).trigger('click');
    expect(
      w.get(marca('mandar-planilha')).attributes('disabled')
    ).toBeDefined();
    expect(w.get(marca('planilha-espera')).text()).toBe(
      'Você acabou de pedir uma planilha. Dá para pedir outra daqui a alguns minutos.'
    );
  });

  it('o servidor segura a planilha pedida há pouco (429): o diálogo fica aberto e diz por quê', async () => {
    RelacionamentosAPI.exportarPessoas.mockRejectedValue(
      Object.assign(new Error('429'), {
        response: {
          status: 429,
          data: { error: 'planilha_pedida_ha_pouco', espera: 120 },
        },
      })
    );
    const w = await abrir();
    await w.get(marca('baixar-planilha')).trigger('click');
    await w.get(marca('mandar-planilha')).trigger('click');
    await flushPromises();
    expect(useAlert).not.toHaveBeenCalled();
    expect(w.get(marca('planilha-espera')).text()).toContain(
      'Você acabou de pedir uma planilha.'
    );
    expect(
      w.get(marca('mandar-planilha')).attributes('disabled')
    ).toBeDefined();
  });

  it('no celular "Baixar planilha" é a última linha da lista', async () => {
    const w = await abrir();
    const noFim = w.get(marca('baixar-no-fim'));
    expect(noFim.text()).toBe('Baixar esta lista em planilha');
    expect(noFim.classes()).toContain('sm:hidden');
    await noFim.trigger('click');
    expect(w.find(marca('dialogo-planilha')).exists()).toBe(true);
  });

  it('quem não pode exportar contato não vê "Baixar planilha"', async () => {
    pode.exportar = false;
    const w = await abrir();
    expect(w.find(marca('baixar-planilha')).exists()).toBe(false);
    expect(w.find(marca('baixar-no-fim')).exists()).toBe(false);
    expect(w.find(marca('nova-pessoa')).exists()).toBe(true);
  });

  it('a planilha que falha avisa e o diálogo fica aberto', async () => {
    RelacionamentosAPI.exportarPessoas.mockRejectedValue(erroHttp(500));
    const w = await abrir();
    await w.get(marca('baixar-planilha')).trigger('click');
    await w.get(marca('mandar-planilha')).trigger('click');
    await flushPromises();
    expect(useAlert).toHaveBeenCalledWith(
      'Não consegui pedir a planilha. Tente de novo.'
    );
    expect(w.find(marca('dialogo-planilha')).exists()).toBe(true);
  });

  it('tirar etiquetas: manda as escolhidas, avisa com "Desfazer", e desfazer recoloca em quem tinha', async () => {
    LabelsAPI.get.mockResolvedValue({
      data: {
        payload: [
          { title: 'site', color: '#000000' },
          { title: 'feira', color: '#1F6FEB' },
        ],
      },
    });
    RelacionamentosAPI.tirarEtiqueta.mockResolvedValue({
      data: { tiradas: 1, de_fora: [] },
    });
    RelacionamentosAPI.aplicarEtiqueta.mockResolvedValue({
      data: { aplicadas: 1, de_fora: [] },
    });
    const w = await abrir();
    await w.get(`${marca('marcar')} input`).setValue(true);
    await w.get(marca('etiqueta')).trigger('click');
    await flushPromises();
    await w.get('[data-modo="tirar"]').setValue(true);
    // Ana só tem "feira": "site" nem aparece.
    expect(w.find('[data-etiqueta="site"]').exists()).toBe(false);
    expect(w.get(marca('etiquetas')).text()).toContain('feira· 1 pessoa');
    await w.get('[data-etiqueta="feira"] input').setValue(true);
    expect(w.get('[data-confirmar]').text()).toBe('Tirar de 1 pessoa');
    await w.get('[data-confirmar]').trigger('click');
    await flushPromises();
    expect(RelacionamentosAPI.tirarEtiqueta).toHaveBeenCalledWith({
      pessoa_ids: [1],
      etiquetas: ['feira'],
    });
    expect(RelacionamentosAPI.aplicarEtiqueta).not.toHaveBeenCalled();
    expect(useAlert).not.toHaveBeenCalled();
    const aviso = '[data-carteira="aviso-vivo"]';
    expect(w.get(aviso).text()).toContain('Pronto: tirei “feira” de 1 pessoa.');
    expect(w.get(marca('aviso-da-lista')).text()).toBe(
      'Pronto: tirei “feira” de 1 pessoa.'
    );
    await w.get('[data-carteira="desfazer"]').trigger('click');
    await flushPromises();
    expect(RelacionamentosAPI.aplicarEtiqueta).toHaveBeenCalledWith({
      pessoa_ids: [1],
      etiquetas: ['feira'],
    });
    expect(w.get(aviso).text()).toBe(
      'Pronto: as etiquetas voltaram para quem tinha.'
    );
    expect(w.find('[data-carteira="desfazer"]').exists()).toBe(false);
    // Marcar alguém de novo é a próxima ação: o aviso sai.
    await w.get(`${marca('marcar')} input`).setValue(true);
    expect(w.find(aviso).exists()).toBe(false);
  });

  it('abre na ordem guardada e grava a nova na mesma preferência da lista de hoje', async () => {
    preferencias.valores = { contacts_sort_by: '-city' };
    const w = await abrir();
    expect(paramsDe('pessoas')[0]).toEqual(
      expect.objectContaining({ ordem: 'cidade_z_a' })
    );
    await w.get('[role="option"][data-value="email_a_z"]').trigger('click');
    await flushPromises();
    expect(preferencias.gravar).toHaveBeenCalledWith({
      contacts_sort_by: 'email',
    });
    expect(paramsDe('pessoas').at(-1)).toEqual(
      expect.objectContaining({ ordem: 'email_a_z' })
    );
  });

  it('"No site agora" pede ao servidor o grupo de quem está online', async () => {
    RelacionamentosAPI.contagensDePessoas.mockResolvedValue({
      data: { todos: 1, clientes: 1, ativos_agora: 1 },
    });
    const w = await abrir();
    expect(w.get('[data-grupo="ativos_agora"]').text()).toContain(
      'No site agora'
    );
    await w.get('[data-grupo="ativos_agora"]').trigger('click');
    await flushPromises();
    expect(paramsDe('pessoas').at(-1)).toEqual(
      expect.objectContaining({ grupo: 'ativos_agora' })
    );
  });

  it('as pessoas marcadas vão para o Guia como contexto da tela', async () => {
    const w = await abrir();
    expect(contextoAtual(rota).selecionados).toBeUndefined();
    await w.get(`${marca('marcar')} input`).setValue(true);
    expect(contextoAtual(rota).selecionados).toEqual({
      recurso: 'contacts',
      ids: [1],
      total: 1,
    });
  });
});
