import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { defineComponent, h, reactive } from 'vue';
import { config, mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import TopoDaConexao from './TopoDaConexao.vue';
import CorpoDaConexao from './CorpoDaConexao.vue';
import { quando } from './quando';
import { usuarioCurto } from './usuarioCurto';

// #3703 PR 1 — o topo e o corpo da aba Conexão com o Aggilizador no desenho novo. Os dois leem a mesma conexão
// (useConexaoDaCotacao): aqui sobem juntos, como na página.
const api = vi.hoisted(() => ({
  getConnection: vi.fn(),
  getQuoteAgent: vi.fn(),
  connect: vi.fn(),
  rescan: vi.fn(),
  reconnect: vi.fn(),
  removeConnection: vi.fn(),
}));
vi.mock('dashboard/api/autonomiaInsurance', () => ({ default: api }));

const permissoes = vi.hoisted(() => ({
  insurance_manage: true,
  autonomia_manage: true,
}));
vi.mock('dashboard/composables/useCanManage', async () => {
  const { computed } = await import('vue');
  return { useCanManage: chave => computed(() => permissoes[chave]) };
});

const push = vi.hoisted(() => vi.fn());
const replace = vi.hoisted(() => vi.fn());
const rota = vi.hoisted(() => ({ params: { accountId: '7' }, query: {} }));
vi.mock('vue-router', () => ({
  useRouter: () => ({ push, replace }),
  useRoute: () => rota,
}));

const seguradoras = (n, extra = {}) =>
  Array.from({ length: n }, (_, i) => ({
    code: `s${i}`,
    name: `Seguradora ${i}`,
    enabled: true,
    integration_status: 'ready',
    ...extra,
  }));

const produtosDaCorretora = [
  {
    product: 'auto',
    label: 'Automóvel',
    enabled: true,
    insurers: seguradoras(12),
  },
  {
    product: 'residencial',
    label: 'Residencial',
    enabled: true,
    insurers: seguradoras(8),
  },
  {
    product: 'empresarial',
    label: 'Empresarial',
    enabled: true,
    insurers: seguradoras(6),
  },
  { product: 'vida', label: 'Vida', enabled: true, insurers: seguradoras(4) },
  { product: 'consorcio', label: 'Consórcio', enabled: false, insurers: [] },
];

const pronta = (extra = {}) => ({
  provider: 'agger',
  status: 'ready',
  username_hint: 'co***@exemplo.com.br',
  external_account_label: 'Corretora Exemplo',
  capabilities: { products: produtosDaCorretora },
  last_authenticated_at: '2026-12-11T12:01:00Z',
  last_healthcheck_at: '2026-12-11T12:00:00Z',
  last_capability_scan_at: '2026-12-01T10:35:00Z',
  encryption_available: true,
  failure: null,
  insurers_pending_auth: null,
  ...extra,
});

const nuncaConectou = (extra = {}) => ({
  provider: 'agger',
  status: 'not_configured',
  username_hint: '',
  capabilities: [],
  encryption_available: true,
  failure: null,
  ...extra,
});

const lia = (extra = {}) => ({
  id: 9,
  name: 'Lia',
  enabled: true,
  status: 'active',
  tem_onde_trabalhar: true,
  specialists: [
    { slug: 'cotacao_auto', name: 'Cotação de automóvel', ramo: 'auto' },
    {
      slug: 'cotacao_residencial',
      name: 'Cotação residencial',
      ramo: 'residencial',
    },
    {
      slug: 'cotacao_empresarial',
      name: 'Cotação empresarial',
      ramo: 'empresarial',
    },
  ],
  channels: [{ id: 3, name: 'WhatsApp Vendas' }],
  ...extra,
});

// #3703 PR 3 — o "Pedir ajuda" lê o e-mail do suporte da instalação, e o recado a quem cuida lê os administradores.
// Sem e-mail na instalação, o "Pedir ajuda" leva à Central de Ajuda; com e-mail, abre o e-mail pronto. O recado a
// quem cuida lê os administradores da conta.
const abrirEmail = vi.hoisted(() => vi.fn());
const copiarTexto = vi.hoisted(() => vi.fn());
vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: copiarTexto,
}));
vi.mock(
  'dashboard/routes/dashboard/settings/inbox/canais/adicionar/abrirEmail',
  () => ({ abrirEmail })
);
const loja = createStore({
  state: { email: '', pessoas: [] },
  getters: {
    'globalConfig/get': state => ({
      whatsappConnectionHelpEmail: state.email,
    }),
    'agents/getAgents': state => state.pessoas,
    getCurrentUser: () => ({ id: 1, name: 'Ana' }),
    'accounts/getAccount': () => () => ({ name: 'Corretora Exemplo' }),
  },
  actions: { 'agents/get': () => {} },
});
config.global.plugins = [...config.global.plugins, loja];
// A confirmação do Desconectar abre num diálogo teleportado: aqui fica no lugar, para a spec achar.
config.global.stubs = {
  ...config.global.stubs,
  TeleportWithDirection: { template: '<div><slot /></div>' },
};

// O jsdom não tem o <dialog> modal: abrir e fechar só mudam o `open`.
HTMLDialogElement.prototype.showModal = function showModal() {
  this.open = true;
};
HTMLDialogElement.prototype.close = function close() {
  this.open = false;
};

const AbaAntiga = defineComponent({
  name: 'AbaAntiga',
  template: '<div data-aba-antiga />',
});

const Pagina = defineComponent({
  setup: () => () => h('div', [h(TopoDaConexao), h(CorpoDaConexao)]),
});

let wrapper;
const montar = async (opcoes = {}) => {
  wrapper = mount(Pagina, {
    ...opcoes,
    global: {
      stubs: {
        RouterLink: { props: ['to'], template: '<a data-link><slot /></a>' },
        InsuranceConnectionsTab: AbaAntiga,
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const frase = () => wrapper.get('[data-titulo-da-tela]').text();

describe('Conexão com o Aggilizador no desenho novo', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    rota.query = {};
    loja.state.email = '';
    loja.state.pessoas = [];
    permissoes.insurance_manage = true;
    permissoes.autonomia_manage = true;
    api.getConnection.mockResolvedValue({ data: { payload: pronta() } });
    api.getQuoteAgent.mockResolvedValue({ data: { payload: lia() } });
  });

  afterEach(() => {
    wrapper?.unmount();
    vi.useRealTimers();
  });

  it('pronta e cotando: a frase conta os produtos que o agente cota, com a corretora, o usuário e o selo verde', async () => {
    await montar();

    expect(frase()).toBe('INSURANCE.AGENTE_NOVO.TOPO.COTANDO');
    const apoio = wrapper.get('[data-topo-apoio]').text();
    expect(apoio).toContain('Corretora Exemplo');
    // O usuário mascarado fica só no cartão "Sua conexão".
    expect(apoio).not.toContain('co***@exemplo.com.br');
    expect(wrapper.get('[data-topo-selo]').attributes('data-tom')).toBe('ok');
    expect(wrapper.find('[data-passo-do-agente]').exists()).toBe(false);
    expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
  });

  it('pronta: a grade tem o que o agente cota, e o que ele não cota vira uma linha embaixo', async () => {
    await montar();

    const produtos = wrapper.findAll('[data-produto]');
    expect(produtos).toHaveLength(3);
    expect(produtos.some(p => p.text().includes('Vida'))).toBe(false);
    // O "não cota" vem explicado: o que acontece se o cliente pedir.
    expect(wrapper.get('[data-outros-produtos]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.ALERTA.PRODUTO.NAO_COTA_LISTA'
    );
    expect(wrapper.find('[data-agente-cota]').exists()).toBe(true);
    expect(wrapper.get('[data-usuario]').text()).toBe('co•••@exemplo.com.br');
  });

  it('produto sem nome do Aggilizador: nenhum código nosso aparece cru', async () => {
    const conexao = pronta();
    conexao.capabilities.products = [
      { product: 'ramo_100', enabled: true, insurers: seguradoras(2) },
    ];
    api.getConnection.mockResolvedValue({ data: { payload: conexao } });
    // Sem agente, a grade tem todos os produtos: o nome aparece no cartão.
    api.getQuoteAgent.mockResolvedValue({ data: { payload: null } });
    await montar();

    const produto = wrapper.get('[data-produto]').text();
    expect(produto).toContain('INSURANCE.CAPABILITIES.UNNAMED_BRANCH');
    expect(produto).not.toContain('ramo_100');
  });

  it('sem agente: o topo leva a criar o Agente de Cotação, na aba dele', async () => {
    api.getQuoteAgent.mockResolvedValue({ data: { payload: null } });
    await montar();

    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.PRONTA');
    expect(wrapper.get('[data-passo-do-agente]').attributes('data-passo')).toBe(
      'sem-agente'
    );
    expect(wrapper.get('[data-passo-botao]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.PASSO.SEM_AGENTE.CRIAR'
    );
    await wrapper.get('[data-passo-botao]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_insurance_agent',
      query: { aba: 'agente' },
    });
    // Sem agente, ninguém sabe ainda o que ele vai cotar: nenhum produto ganha "não cota".
    expect(wrapper.find('[data-nao-cota]').exists()).toBe(false);
  });

  it('agente sem canal: o passo é escolher onde ele atende, na página do agente', async () => {
    api.getQuoteAgent.mockResolvedValue({
      data: {
        payload: lia({
          tem_onde_trabalhar: false,
          status: 'paused',
          channels: [],
        }),
      },
    });
    await montar();

    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.PRONTA');
    expect(wrapper.get('[data-passo-do-agente]').attributes('data-passo')).toBe(
      'sem-canal'
    );
    await wrapper.get('[data-passo-botao]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_agent_panel',
      params: { agentId: 9, tab: 'channels' },
    });
  });

  it('agente sem canal, quem não mexe em agentes: o passo leva à aba do agente', async () => {
    permissoes.autonomia_manage = false;
    api.getQuoteAgent.mockResolvedValue({
      data: { payload: lia({ tem_onde_trabalhar: false }) },
    });
    await montar();

    expect(wrapper.get('[data-passo-botao]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.PASSO.VER_AGENTE'
    );
    await wrapper.get('[data-passo-botao]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_insurance_agent',
      query: { aba: 'agente' },
    });
  });

  it('agente pausado: o topo não diz que está cotando e leva à aba do agente', async () => {
    api.getQuoteAgent.mockResolvedValue({
      data: { payload: lia({ status: 'paused' }) },
    });
    await montar();

    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.PRONTA');
    expect(wrapper.get('[data-passo-do-agente]').attributes('data-passo')).toBe(
      'pausado'
    );
  });

  it('o agente não veio: a tela fala só da conexão, sem passo e sem "não cota"', async () => {
    api.getQuoteAgent.mockRejectedValue(new Error('rede'));
    await montar();

    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.PRONTA');
    expect(wrapper.find('[data-passo-do-agente]').exists()).toBe(false);
    expect(wrapper.find('[data-nao-cota]').exists()).toBe(false);
  });

  it('a causa decide antes do status: vagas ocupadas é a tela das vagas, com "Já liberei, tentar agora"', async () => {
    const semVaga = pronta({
      status: 'auth_required',
      failure: { cause: 'sessions_full', actor: 'broker' },
      fora_desde: '2026-12-11T12:00:00Z',
    });
    api.getConnection.mockResolvedValue({ data: { payload: semVaga } });
    api.reconnect.mockResolvedValueOnce({ data: { payload: semVaga } });
    await montar();

    expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.PAROU');
    expect(wrapper.get('[data-topo-selo]').attributes('data-tom')).toBe('mal');
    expect(wrapper.get('[data-titulo-da-falha]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.FALHA.VAGAS.TITULO'
    );
    // A lista que a corretora tem fica, parada, e "Sua conexão" diz o que houve.
    expect(wrapper.get('[data-corpo-pronta]').attributes('data-parado')).toBe(
      'sim'
    );
    expect(
      wrapper.get('[data-estado-da-conexao]').attributes('data-estado')
    ).toBe('vagas');

    // Ainda sem vaga: a tela diz que continua sem vaga, sem trocar de tela.
    await wrapper.get('[data-tentar-agora]').trigger('click');
    await flushPromises();
    expect(api.reconnect).toHaveBeenCalledTimes(1);
    expect(
      wrapper.get('[data-resultado-da-tentativa]').attributes('data-resultado')
    ).toBe('AINDA');

    // Liberou: volta a cotar.
    api.reconnect.mockResolvedValueOnce({ data: { payload: pronta() } });
    await wrapper.get('[data-tentar-agora]').trigger('click');
    await flushPromises();
    expect(frase()).toBe('INSURANCE.AGENTE_NOVO.TOPO.COTANDO');
    expect(wrapper.find('[data-destaque-da-falha]').exists()).toBe(false);
  });

  it('vagas, quem só vê: o recado pronto para quem cuida, que é quem administra a conta', async () => {
    permissoes.insurance_manage = false;
    // Ana (quem olha a tela) também administra, mas não aparece como quem resolve: o recado iria para ela mesma.
    loja.state.pessoas = [
      { id: 1, name: 'Ana', role: 'administrator' },
      { id: 2, name: 'Bruno', role: 'administrator' },
      { id: 3, name: 'Carla', role: 'agent' },
    ];
    api.getConnection.mockResolvedValue({
      data: {
        payload: pronta({
          status: 'auth_required',
          failure: { cause: 'sessions_full', actor: 'broker' },
        }),
      },
    });
    await montar();

    expect(wrapper.find('[data-tentar-agora]').exists()).toBe(false);
    expect(wrapper.find('[data-recado-para-quem-cuida]').exists()).toBe(true);
    // Há um administrador: o texto o nomeia (a chave QUEM.TEXTO), em vez de "quem cuida da conta".
    expect(wrapper.get('[data-quem-cuida]').text()).toContain(
      'INSURANCE.CONEXAO_NOVA.FALHA.QUEM.TEXTO'
    );
    expect(wrapper.get('[data-quem-cuida]').text()).not.toContain('NINGUEM');

    // Só a própria Ana administra: ninguém sobra para mandar o recado, e a tela diz isso em vez de mandar para ela.
    wrapper.unmount();
    loja.state.pessoas = [{ id: 1, name: 'Ana', role: 'administrator' }];
    await montar();
    expect(wrapper.get('[data-quem-cuida]').text()).toContain(
      'INSURANCE.CONEXAO_NOVA.FALHA.QUEM.NINGUEM'
    );
    expect(wrapper.find('[data-abrir-desconectar]').exists()).toBe(false);
  });

  it('falha sem a lista parada (sem cofre): a recusa antiga de seguradora não aparece junto da falha', async () => {
    api.getConnection.mockResolvedValue({
      data: {
        payload: pronta({
          status: 'auth_required',
          failure: { cause: 'credential_rejected', actor: 'broker' },
          encryption_available: false,
          insurers_pending_auth: {
            codes: ['sancor'],
            names: ['Sancor'],
            observed_at: '2026-12-09T22:34:00Z',
          },
        }),
      },
    });
    await montar();

    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.FALHA.TOPO.SEM_COFRE');
    expect(wrapper.find('[data-recusa]').exists()).toBe(false);
  });

  it('seguradora recusou numa cotação: a tela nova mostra quem, onde arrumar e que o agente segue cotando', async () => {
    api.getConnection.mockResolvedValue({
      data: {
        payload: pronta({
          insurers_pending_auth: {
            codes: ['sancor'],
            names: ['Sancor'],
            observed_at: '2026-12-09T22:34:00Z',
          },
        }),
      },
    });
    await montar();

    expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
    expect(frase()).toBe('INSURANCE.AGENTE_NOVO.TOPO.COTANDO');
    expect(wrapper.get('[data-topo-selo]').attributes('data-tom')).toBe('esp');
    const recusa = wrapper.get('[data-recusa]').text();
    expect(recusa).toContain('INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA.TITULO_UMA');
    expect(recusa).toContain(
      'INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA.SEGUE_COTANDO'
    );
    expect(recusa).toContain('INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA.ARRUMAR');
    expect(recusa).toContain('INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA.VISTA');
    // Uma só, pelo nome: sem a linha de nomes repetida.
    expect(wrapper.find('[data-recusa-nomes]').exists()).toBe(false);
  });

  it('recusa com o agente pausado: o passo do topo é o do agente, e a recusa fica no corpo', async () => {
    api.getConnection.mockResolvedValue({
      data: {
        payload: pronta({
          insurers_pending_auth: {
            codes: ['sancor'],
            names: ['Sancor'],
            by_code: { sancor: 'Sancor' },
            observed_at: '2026-12-09T22:34:00Z',
          },
        }),
      },
    });
    api.getQuoteAgent.mockResolvedValue({
      data: { payload: lia({ status: 'paused' }) },
    });
    await montar();

    expect(wrapper.get('[data-passo-do-agente]').attributes('data-passo')).toBe(
      'pausado'
    );
    const recusa = wrapper.get('[data-recusa]');
    expect(recusa.attributes('data-passo')).toBeUndefined();
    expect(recusa.find('[data-passo-botao]').exists()).toBe(false);
    expect(recusa.findAll('[data-recusa-passos] li')).toHaveLength(3);
  });

  it('seguradoras recusando nos produtos do agente: o produto diz quem e quantas cotam; nos outros, nada', async () => {
    const conexao = pronta();
    conexao.capabilities.products = [
      {
        product: 'auto',
        label: 'Automóvel',
        enabled: true,
        insurers: [
          ...seguradoras(10),
          {
            code: 'bp',
            name: 'Bp Assinatura',
            enabled: false,
            integration_status: 'auth_required',
          },
          {
            code: 'darwin',
            name: 'Darwin',
            enabled: false,
            integration_status: 'auth_required',
          },
        ],
      },
      {
        product: 'vida',
        label: 'Vida',
        enabled: true,
        insurers: [
          {
            code: 'x',
            name: 'Outra',
            enabled: false,
            integration_status: 'auth_required',
          },
        ],
      },
    ];
    api.getConnection.mockResolvedValue({ data: { payload: conexao } });
    await montar();

    expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
    const produtos = wrapper.findAll('[data-produto]');
    const [auto] = produtos;
    expect(auto.attributes('data-alerta')).toBe('recusa');
    expect(auto.get('[data-selo-alerta]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.ALERTA.PRODUTO.SEM_VARIAS'
    );
    expect(auto.text()).toContain(
      'INSURANCE.CONEXAO_NOVA.ALERTA.PRODUTO.COTAM_DE'
    );
    // Os nomes já estão no passo do topo: o cartão não repete.
    expect(auto.find('[data-recusou-no-produto]').exists()).toBe(false);
    // Vida o agente não cota: fora da grade, sem alerta.
    expect(produtos).toHaveLength(1);
    expect(wrapper.find('[data-outros-produtos]').exists()).toBe(true);
    // O passo do topo junta quem recusou nos produtos do agente: as duas, pelo nome, com o "Conferir agora".
    expect(
      wrapper.get('[data-passo="recusa"]').find('[data-passo-botao]').exists()
    ).toBe(true);
    expect(wrapper.findAll('[data-recusa]')).toHaveLength(1);
    expect(wrapper.get('[data-recusa]').text()).toContain(
      'INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA.TITULO'
    );
    expect(wrapper.find('[data-recusa-nomes]').exists()).toBe(true);
    expect(wrapper.get('[data-topo-selo]').attributes('data-tom')).toBe('esp');
  });

  it('produto do agente sem seguradora: diz o que conferir e onde', async () => {
    const conexao = pronta();
    conexao.capabilities.products = [
      ...produtosDaCorretora.slice(0, 2),
      {
        product: 'empresarial',
        label: 'Empresarial',
        enabled: true,
        insurers: [],
      },
    ];
    api.getConnection.mockResolvedValue({ data: { payload: conexao } });
    await montar();

    const empresarial = wrapper
      .findAll('[data-produto]')
      .find(p => p.text().includes('Empresarial'));
    expect(empresarial.attributes('data-alerta')).toBe('sem_seguradora');
    expect(empresarial.get('[data-selo-alerta]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.ALERTA.PRODUTO.SEM_SEGURADORA'
    );
    expect(empresarial.get('[data-conferir-seguradoras]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.ALERTA.PRODUTO.CONFERIR'
    );
    expect(wrapper.find('[data-recusa]').exists()).toBe(false);
    expect(wrapper.get('[data-topo-selo]').attributes('data-tom')).toBe('esp');
  });

  it('nenhum produto liberado: o topo diz e leva ao "Conferir agora"; quem só vê recebe a quem pedir', async () => {
    api.rescan.mockResolvedValue({
      data: { payload: pronta({ status: 'discovering' }) },
    });
    api.getConnection.mockResolvedValue({
      data: { payload: pronta({ capabilities: { products: [] } }) },
    });
    await montar();

    expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.ALERTA.SEM_PRODUTO.FRASE');
    expect(wrapper.get('[data-passo-do-agente]').attributes('data-passo')).toBe(
      'sem-produto'
    );
    expect(wrapper.find('[data-sem-produto]').exists()).toBe(true);
    // Um só "Conferir agora": o do topo.
    expect(wrapper.find('[data-conferir-agora]').exists()).toBe(false);
    await wrapper.get('[data-passo-botao]').trigger('click');
    expect(api.rescan).toHaveBeenCalled();
    wrapper.unmount();

    permissoes.insurance_manage = false;
    await montar();
    expect(wrapper.find('[data-passo-botao]').exists()).toBe(false);
    expect(wrapper.get('[data-passo-do-agente]').text()).toContain(
      'INSURANCE.CONEXAO_NOVA.ALERTA.SEM_PRODUTO.TEXTO_SO_VE'
    );
  });

  it('a mesma seguradora na cotação e na leitura, com nomes diferentes: conta uma vez só', async () => {
    const conexao = pronta({
      insurers_pending_auth: {
        codes: ['darwin'],
        names: ['Darwin'],
        by_code: { darwin: 'Darwin' },
        observed_at: '2026-12-09T22:34:00Z',
      },
    });
    conexao.capabilities.products = [
      {
        product: 'auto',
        label: 'Automóvel',
        enabled: true,
        insurers: [
          ...seguradoras(3),
          {
            code: 'darwin',
            name: 'Darwin Seguros',
            enabled: false,
            integration_status: 'auth_required',
          },
        ],
      },
    ];
    api.getConnection.mockResolvedValue({ data: { payload: conexao } });
    await montar();

    expect(wrapper.get('[data-recusa]').text()).toContain(
      'INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA.TITULO_UMA'
    );
  });

  it('todas as seguradoras recusando nos produtos do agente: o topo não diz que ele cota', async () => {
    const conexao = pronta();
    conexao.capabilities.products = [
      {
        product: 'auto',
        label: 'Automóvel',
        enabled: true,
        insurers: seguradoras(2, {
          enabled: false,
          integration_status: 'auth_required',
        }),
      },
    ];
    api.getConnection.mockResolvedValue({ data: { payload: conexao } });
    await montar();

    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.PRONTA');
    expect(wrapper.get('[data-topo-selo]').text()).toContain(
      'INSURANCE.CONEXAO_NOVA.ALERTA.SELO.PRONTO'
    );
  });

  it('registro antigo da cotação, sem by_code: a seguradora que a leitura também nomeia conta uma vez', async () => {
    const conexao = pronta({
      insurers_pending_auth: {
        codes: ['darwin'],
        names: ['Darwin'],
        observed_at: '2026-12-09T22:34:00Z',
      },
    });
    conexao.capabilities.products = [
      {
        product: 'auto',
        label: 'Automóvel',
        enabled: true,
        insurers: [
          ...seguradoras(3),
          {
            code: 'darwin',
            name: 'Darwin Seguros',
            enabled: false,
            integration_status: 'auth_required',
          },
        ],
      },
    ];
    api.getConnection.mockResolvedValue({ data: { payload: conexao } });
    await montar();

    expect(wrapper.get('[data-recusa]').text()).toContain(
      'INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA.TITULO_UMA'
    );
  });

  it('todas recusando só na cotação (a leitura ainda as dá como liberadas): o topo não diz que o agente cota', async () => {
    const conexao = pronta({
      insurers_pending_auth: {
        codes: ['s0', 's1'],
        names: ['Seguradora 0', 'Seguradora 1'],
        by_code: { s0: 'Seguradora 0', s1: 'Seguradora 1' },
        observed_at: '2026-12-09T22:34:00Z',
      },
    });
    conexao.capabilities.products = [
      {
        product: 'auto',
        label: 'Automóvel',
        enabled: true,
        insurers: seguradoras(2),
      },
    ];
    api.getConnection.mockResolvedValue({ data: { payload: conexao } });
    await montar();

    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.PRONTA');
    const auto = wrapper.get('[data-produto]');
    expect(auto.attributes('data-alerta')).toBe('sem_seguradora');
    expect(auto.find('[data-recusou-no-produto]').exists()).toBe(false);
    expect(wrapper.get('[data-passo="recusa"]').text()).toContain(
      'INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA.TITULO'
    );
    // Todas recusando: o problema é a senha, não liberar; e não há "outras" para seguir cotando.
    expect(auto.get('[data-selo-alerta]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.ALERTA.PRODUTO.SEM_VARIAS'
    );
    expect(auto.find('[data-conferir-seguradoras]').exists()).toBe(false);
    expect(wrapper.get('[data-recusa-segue]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA.SEGUE_NENHUMA'
    );
  });

  it('recusa com a lista relida depois: diz que o toque funcionou e que falta a próxima cotação', async () => {
    api.getConnection.mockResolvedValue({
      data: {
        payload: pronta({
          last_capability_scan_at: '2026-12-09T23:00:00Z',
          insurers_pending_auth: {
            codes: ['sancor'],
            names: ['Sancor'],
            by_code: { sancor: 'Sancor' },
            observed_at: '2026-12-09T22:34:00Z',
          },
        }),
      },
    });
    await montar();

    const recusa = wrapper.get('[data-recusa]');
    expect(recusa.find('[data-recusa-conferida]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA.CONFERIDA'
    );
    expect(recusa.text()).not.toContain(
      'INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA.VISTA'
    );
    // O passo 3 (tocar em Conferir agora) já foi feito: sobram os 2 do Aggilizador, e o botão sai do foco.
    expect(recusa.findAll('[data-recusa-passos] li')).toHaveLength(2);
    expect(recusa.text()).not.toContain(
      'INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA.ARRUMAR_3'
    );
  });

  it('produtos nunca lidos: o passo é ler, sem dizer que nada está liberado', async () => {
    api.getConnection.mockResolvedValue({
      data: {
        payload: pronta({
          capabilities: { products: [] },
          last_capability_scan_at: null,
        }),
      },
    });
    await montar();

    expect(wrapper.get('[data-passo-do-agente]').text()).toContain(
      'INSURANCE.CONEXAO_NOVA.ALERTA.SEM_PRODUTO.NAO_LIDO_TITULO'
    );
    expect(wrapper.find('[data-sem-produto]').exists()).toBe(false);
    expect(wrapper.find('[data-passo-botao]').exists()).toBe(true);
  });

  it('primeira vez: o formulário e o que acontece depois; sem os dois campos, aponta o que falta e não envia', async () => {
    api.getConnection.mockResolvedValue({ data: { payload: nuncaConectou() } });
    await montar();

    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.PRIMEIRA');
    expect(wrapper.find('[data-o-que-acontece]').exists()).toBe(true);
    await wrapper.get('[data-form-primeira]').trigger('submit');
    expect(api.connect).not.toHaveBeenCalled();
    expect(wrapper.get('[data-campo-usuario]').attributes('aria-invalid')).toBe(
      'true'
    );
    expect(wrapper.get('[data-campo-senha]').attributes('aria-invalid')).toBe(
      'true'
    );
  });

  it('primeira vez: conecta com o usuário sem espaço e passa a acompanhar as etapas', async () => {
    api.getConnection.mockResolvedValue({ data: { payload: nuncaConectou() } });
    api.connect.mockResolvedValue({
      data: {
        payload: pronta({
          status: 'discovering',
          last_capability_scan_at: null,
          capabilities: [],
        }),
      },
    });
    await montar();

    await wrapper
      .get('[data-campo-usuario]')
      .setValue('  corretora@exemplo.com.br ');
    await wrapper.get('[data-campo-senha]').setValue('segredo');
    await wrapper.get('[data-form-primeira]').trigger('submit');
    await flushPromises();

    expect(api.connect).toHaveBeenCalledWith({
      username: 'corretora@exemplo.com.br',
      password: 'segredo',
    });
    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.CONECTANDO');
    const etapas = wrapper.findAll('[data-etapa]');
    expect(etapas.map(e => e.attributes('data-estado'))).toEqual([
      'feito',
      'agora',
      'depois',
    ]);
  });

  it('primeira vez: o envio não voltou, o que foi digitado fica e, na segunda, oferece o suporte', async () => {
    api.getConnection.mockResolvedValue({ data: { payload: nuncaConectou() } });
    api.connect.mockRejectedValue(new Error('rede'));
    await montar();

    await wrapper
      .get('[data-campo-usuario]')
      .setValue('corretora@exemplo.com.br');
    await wrapper.get('[data-campo-senha]').setValue('segredo');
    await wrapper.get('[data-form-primeira]').trigger('submit');
    await flushPromises();

    expect(wrapper.find('[data-erro-ao-conectar]').exists()).toBe(true);
    // A resposta pode ter se perdido depois de guardar: a tela relê o estado antes de pedir de novo.
    expect(api.getConnection).toHaveBeenCalledTimes(2);
    expect(wrapper.get('[data-campo-senha]').element.value).toBe('segredo');
    expect(wrapper.find('[data-erro-de-novo]').exists()).toBe(false);

    await wrapper.get('[data-form-primeira]').trigger('submit');
    await flushPromises();
    expect(wrapper.find('[data-erro-de-novo]').exists()).toBe(true);
  });

  it('primeira vez, quem só vê: o recado para quem cuida, sem formulário', async () => {
    permissoes.insurance_manage = false;
    api.getConnection.mockResolvedValue({ data: { payload: nuncaConectou() } });
    await montar();

    expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.FALHA.TOPO.SO_VE_PRIMEIRA');
    expect(wrapper.find('[data-recado-para-quem-cuida]').exists()).toBe(true);
    expect(wrapper.find('[data-form-primeira]').exists()).toBe(false);
    expect(wrapper.find('[data-corpo-pronta]').exists()).toBe(false);
    // Ninguém cuida na lista: o recado vai para "quem cuida da conta".
    expect(wrapper.get('[data-quem-cuida]').text()).toContain(
      'INSURANCE.CONEXAO_NOVA.FALHA.QUEM.NINGUEM'
    );
  });

  it('primeira vez sem cofre de senhas: nada de formulário, o suporte com o e-mail pronto', async () => {
    loja.state.email = 'suporte@exemplo.com';
    api.getConnection.mockResolvedValue({
      data: { payload: nuncaConectou({ encryption_available: false }) },
    });
    await montar();

    expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.FALHA.TOPO.SEM_COFRE');
    expect(wrapper.find('[data-form-primeira]').exists()).toBe(false);
    expect(wrapper.get('[data-rodape-da-falha]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.FALHA.SUPORTE.RODAPE_EMAIL'
    );
    await wrapper.get('[data-pedir-ajuda]').trigger('click');
    expect(abrirEmail).toHaveBeenCalledTimes(1);
    const email = decodeURIComponent(abrirEmail.mock.calls[0][0]);
    expect(email).toContain('mailto:suporte@exemplo.com');
    expect(email).toContain('INSURANCE.CONEXAO_NOVA.FALHA.AJUDA.SITUACAO');
    expect(push).not.toHaveBeenCalled();
  });

  it('conectando: o 1º passo é "Preparando" antes do login, e a tela acompanha até ficar pronta', async () => {
    vi.useFakeTimers();
    api.getConnection
      .mockResolvedValueOnce({
        data: {
          payload: pronta({
            status: 'provisioning',
            last_capability_scan_at: null,
            capabilities: [],
          }),
        },
      })
      .mockResolvedValue({ data: { payload: pronta() } });
    await montar();

    expect(wrapper.get('[data-etapa]').attributes('data-etapa')).toBe(
      'preparando'
    );
    expect(wrapper.get('[data-topo-selo]').attributes('data-tom')).toBe(
      'neutro'
    );

    await vi.advanceTimersByTimeAsync(3000);
    await flushPromises();
    expect(frase()).toBe('INSURANCE.AGENTE_NOVO.TOPO.COTANDO');
    // Assentou: o agente é lido de novo, porque o que ele cota depende dos produtos lidos agora.
    expect(api.getQuoteAgent).toHaveBeenCalledTimes(2);
  });

  it('saiu da aba com a consulta em voo: a tela para de consultar a conexão', async () => {
    vi.useFakeTimers();
    const conectando = pronta({
      status: 'provisioning',
      last_capability_scan_at: null,
      capabilities: [],
    });
    let responder;
    api.getConnection
      .mockResolvedValueOnce({ data: { payload: conectando } })
      .mockReturnValueOnce(
        new Promise(resolve => {
          responder = resolve;
        })
      )
      .mockResolvedValue({ data: { payload: conectando } });
    await montar();

    await vi.advanceTimersByTimeAsync(3000);
    expect(api.getConnection).toHaveBeenCalledTimes(2);
    wrapper.unmount();
    responder({ data: { payload: conectando } });
    await flushPromises();
    await vi.advanceTimersByTimeAsync(60000);

    expect(api.getConnection).toHaveBeenCalledTimes(2);
    wrapper = null;
  });

  it('conferir agora: lê os produtos de novo, a lista de antes continua e a tela avisa que muda sozinha', async () => {
    api.rescan.mockResolvedValue({
      data: { payload: pronta({ status: 'discovering' }) },
    });
    await montar();

    await wrapper.get('[data-conferir-agora]').trigger('click');
    await flushPromises();

    expect(api.rescan).toHaveBeenCalled();
    expect(wrapper.find('[data-lendo-produtos]').exists()).toBe(true);
    expect(wrapper.findAll('[data-produto]')).toHaveLength(3);
    expect(frase()).toBe('INSURANCE.AGENTE_NOVO.TOPO.COTANDO');
  });

  it('conferir agora sem resposta: avisa que a lista de antes vale', async () => {
    api.rescan.mockRejectedValue(new Error('rede'));
    await montar();

    await wrapper.get('[data-conferir-agora]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-conferir-falhou]').exists()).toBe(true);
    expect(wrapper.findAll('[data-produto]')).toHaveLength(3);
  });

  it('quem só vê a pronta: sem o "Conferir agora"', async () => {
    permissoes.insurance_manage = false;
    await montar();

    expect(wrapper.find('[data-corpo-pronta]').exists()).toBe(true);
    expect(wrapper.find('[data-conferir-agora]').exists()).toBe(false);
  });

  it('carregando: o topo e o corpo em esqueleto', async () => {
    api.getConnection.mockReturnValue(new Promise(() => {}));
    wrapper = mount(Pagina, {
      global: { stubs: { InsuranceConnectionsTab: true } },
    });
    await flushPromises();

    expect(wrapper.find('[data-topo-carregando]').exists()).toBe(true);
    expect(wrapper.find('[data-corpo-carregando]').exists()).toBe(true);
  });

  it('não abriu: o problema no topo com "Abrir de novo"; na segunda, o suporte', async () => {
    api.getConnection.mockRejectedValue(new Error('rede'));
    await montar();

    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.NAO_ABRIU');
    expect(wrapper.find('[data-nao-abriu]').exists()).toBe(true);
    expect(wrapper.find('[data-nao-abriu-de-novo]').exists()).toBe(false);

    await wrapper.get('[data-abrir-de-novo]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-nao-abriu-de-novo]').exists()).toBe(true);
    await wrapper
      .get('[data-nao-abriu-de-novo] [data-pedir-ajuda]')
      .trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'central_de_ajuda',
      params: { accountId: '7' },
    });

    api.getConnection.mockResolvedValue({ data: { payload: pronta() } });
    await wrapper.get('[data-abrir-de-novo]').trigger('click');
    await flushPromises();
    expect(frase()).toBe('INSURANCE.AGENTE_NOVO.TOPO.COTANDO');
  });
});

// #3703 PR 2 — o Aggilizador recusou a senha. `recusas_seguidas` e `fora_desde` vêm do servidor (#3738); sem eles, a
// tela conta só a visita.
const recusada = (extra = {}) =>
  pronta({
    status: 'auth_required',
    failure: { cause: 'credential_rejected', actor: 'broker' },
    ...extra,
  });

describe('Conexão: o Aggilizador recusou a senha', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    rota.query = {};
    loja.state.email = '';
    loja.state.pessoas = [];
    permissoes.insurance_manage = true;
    permissoes.autonomia_manage = true;
    api.getConnection.mockResolvedValue({ data: { payload: recusada() } });
    api.getQuoteAgent.mockResolvedValue({ data: { payload: lia() } });
  });

  afterEach(() => {
    wrapper?.unmount();
    vi.useRealTimers();
  });

  it('#3807: em pausa pelo plano, o cartão toma o topo e o campo da senha nova fica logo abaixo dele', async () => {
    api.getConnection.mockResolvedValue({
      data: { payload: recusada({ fora_desde: '2026-12-11T12:00:00Z' }) },
    });
    const ComPausa = defineComponent({
      setup: () => () =>
        h('div', [
          h(TopoDaConexao, null, {
            plano: ({ senhaAbaixo, naConexao }) =>
              h('div', {
                'data-cartao-da-pausa': '',
                'data-senha-abaixo': String(senhaAbaixo),
                'data-na-conexao': String(naConexao),
              }),
          }),
          h(CorpoDaConexao),
        ]),
    });
    wrapper = mount(ComPausa, {
      global: {
        stubs: {
          RouterLink: { props: ['to'], template: '<a data-link><slot /></a>' },
        },
      },
    });
    await flushPromises();

    expect(wrapper.find('[data-cartao-da-pausa]').exists()).toBe(true);
    // O cartão sabe que o campo está logo abaixo: o passo 2 aponta para ele, sem o botão que traria até aqui.
    expect(
      wrapper.get('[data-cartao-da-pausa]').attributes('data-senha-abaixo')
    ).toBe('true');
    expect(
      wrapper.get('[data-cartao-da-pausa]').attributes('data-na-conexao')
    ).toBe('true');
    expect(
      wrapper
        .get('[data-senha-na-pausa]')
        .find('[data-form-senha-nova]')
        .exists()
    ).toBe(true);
  });

  it('parou de aceitar: o topo diz que o agente parou, desde quando, e leva à senha nova; a lista fica parada', async () => {
    api.getConnection.mockResolvedValue({
      data: { payload: recusada({ fora_desde: '2026-12-11T12:00:00Z' }) },
    });
    await montar();

    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.PAROU');
    expect(wrapper.get('[data-topo-selo]').attributes('data-tom')).toBe('mal');
    const destaque = wrapper.get('[data-senha-recusada]');
    expect(destaque.attributes('data-nivel')).toBe('mudou');
    expect(destaque.text()).toContain(
      'INSURANCE.CONEXAO_NOVA.SENHA.MUDOU.DESDE'
    );
    // O campo da senha nova já vem aberto: a resposta fica a um toque.
    expect(destaque.find('[data-form-senha-nova]').exists()).toBe(true);
    expect(destaque.find('[data-aviso-bloqueio]').exists()).toBe(false);

    expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
    expect(wrapper.get('[data-corpo-pronta]').attributes('data-parado')).toBe(
      'sim'
    );
    expect(wrapper.find('[data-lista-parada]').exists()).toBe(true);
    expect(wrapper.find('[data-conferir-agora]').exists()).toBe(false);
    expect(wrapper.get('[data-conexao-recusada]').text()).toContain(
      'INSURANCE.CONEXAO_NOVA.CONEXAO.RECUSOU_QUANDO'
    );
  });

  it('senha recusada com uma seguradora recusando também: a senha vence, sem o alerta da seguradora', async () => {
    // Sem agente cotando, o alerta da seguradora ficaria no corpo (não no topo): é ali que a senha tem de vencer.
    api.getQuoteAgent.mockResolvedValue({ data: { payload: null } });
    const conexao = recusada({
      insurers_pending_auth: {
        codes: ['darwin'],
        names: ['Darwin'],
        by_code: { darwin: 'Darwin' },
        observed_at: '2026-12-09T22:34:00Z',
      },
    });
    conexao.capabilities.products = [
      {
        product: 'auto',
        label: 'Automóvel',
        enabled: true,
        insurers: [
          ...seguradoras(2),
          { code: 'darwin', name: 'Darwin', enabled: true },
        ],
      },
      { product: 'vida', label: 'Vida', enabled: true, insurers: [] },
    ];
    api.getConnection.mockResolvedValue({ data: { payload: conexao } });
    await montar();

    expect(wrapper.find('[data-senha-recusada]').exists()).toBe(true);
    expect(wrapper.get('[data-topo-selo]').attributes('data-tom')).toBe('mal');
    expect(wrapper.find('[data-recusa]').exists()).toBe(false);
    expect(wrapper.find('[data-conferir-agora]').exists()).toBe(false);
    expect(wrapper.find('[data-lista-parada]').exists()).toBe(true);
    // Os cartões também: nem seguradora recusando nem produto sem seguradora viram alerta com a senha parada.
    expect(wrapper.findAll('[data-produto]').length).toBe(2);
    expect(wrapper.find('[data-alerta]').exists()).toBe(false);
    // Nem a contagem: "3 de 4 cotam" contradiria o "parou" do topo.
    const auto = wrapper.findAll('[data-produto]')[0].text();
    expect(auto).toContain('INSURANCE.CONEXAO_NOVA.PRODUTOS.SEGURADORAS');
    expect(auto).not.toContain('COTAM_DE');
  });

  it('lista parada com agente: some também a linha do que ele não cota', async () => {
    const conexao = recusada({
      capabilities: {
        products: [
          ...produtosDaCorretora,
          {
            product: 'vida',
            label: 'Vida',
            enabled: true,
            insurers: seguradoras(2),
          },
        ],
      },
    });
    api.getConnection.mockResolvedValue({ data: { payload: conexao } });
    await montar();

    expect(wrapper.find('[data-agente-cota]').exists()).toBe(false);
    expect(wrapper.find('[data-outros-produtos]').exists()).toBe(false);
  });

  it('senha aceita com uma seguradora recusando: o aviso dela confirma a senha nova e diz o que falta', async () => {
    vi.useFakeTimers();
    const pendente = {
      insurers_pending_auth: {
        codes: ['darwin'],
        names: ['Darwin'],
        by_code: { darwin: 'Darwin' },
        observed_at: '2026-12-09T22:34:00Z',
      },
    };
    api.connect.mockResolvedValue({
      data: { payload: recusada({ status: 'authenticating' }) },
    });
    await montar();
    await wrapper.get('[data-campo-senha-nova]').setValue('nova');
    await wrapper.get('[data-form-senha-nova]').trigger('submit');
    await flushPromises();

    api.getConnection.mockResolvedValue({
      data: { payload: pronta(pendente) },
    });
    await vi.advanceTimersByTimeAsync(3000);
    await flushPromises();

    const aviso = wrapper.get('[data-passo="recusa"]');
    expect(aviso.get('[data-recusa-senha-ok]').attributes('role')).toBe(
      'status'
    );
    expect(aviso.text()).toContain(
      'INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA.TITULO_UMA_FALTA'
    );
    expect(aviso.text()).toContain(
      'INSURANCE.CONEXAO_NOVA.ALERTA.RECUSA.ARRUMAR_1_UMA'
    );
    expect(wrapper.find('[data-senha-ok]').exists()).toBe(false);
  });

  it('sem `fora_desde` (antes do #3738): a tela não inventa a hora', async () => {
    await montar();

    expect(wrapper.get('[data-senha-recusada]').text()).not.toContain(
      'SENHA.MUDOU.DESDE'
    );
    expect(wrapper.get('[data-conexao-recusada]').text()).toContain(
      'INSURANCE.CONEXAO_NOVA.CONEXAO.RECUSOU'
    );
  });

  it('sem agente: a frase fala da conexão, não de um agente que não existe', async () => {
    api.getQuoteAgent.mockResolvedValue({ data: { payload: null } });
    await montar();

    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.PAROU_SEM_AGENTE');
  });

  it('senha nova: manda só a senha (o usuário fica o guardado) e acompanha a conferência', async () => {
    vi.useFakeTimers();
    api.connect.mockResolvedValue({
      // Enquanto confere, o servidor mantém a recusa antiga em `failure`.
      data: { payload: recusada({ status: 'authenticating' }) },
    });
    await montar();

    expect(wrapper.get('[data-mesmo-usuario]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.SENHA.FORM.MESMO_USUARIO'
    );
    await wrapper.get('[data-campo-senha-nova]').setValue('nova');
    await wrapper.get('[data-form-senha-nova]').trigger('submit');
    await flushPromises();

    expect(api.connect).toHaveBeenCalledWith({
      username: undefined,
      password: 'nova',
    });
    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.CONFERINDO_SENHA');
    expect(wrapper.find('[data-corpo-conferindo-senha]').exists()).toBe(true);

    // O Aggilizador aceitou: a tela pronta, com o aviso verde.
    api.getConnection.mockResolvedValue({ data: { payload: pronta() } });
    await vi.advanceTimersByTimeAsync(3000);
    await flushPromises();
    expect(wrapper.find('[data-senha-ok]').exists()).toBe(true);
    expect(frase()).toBe('INSURANCE.AGENTE_NOVO.TOPO.COTANDO');
  });

  it('o usuário também mudou: manda os dois, e sem o usuário aponta o que falta', async () => {
    api.connect.mockResolvedValue({
      data: { payload: recusada({ status: 'authenticating', failure: null }) },
    });
    await montar();

    await wrapper.get('[data-usuario-mudou]').trigger('click');
    await wrapper.get('[data-campo-senha-nova]').setValue('nova');
    await wrapper.get('[data-form-senha-nova]').trigger('submit');
    expect(api.connect).not.toHaveBeenCalled();
    expect(
      wrapper.get('[data-campo-usuario-novo]').attributes('aria-invalid')
    ).toBe('true');

    await wrapper.get('[data-campo-usuario-novo]').setValue(' novo@x.com ');
    await wrapper.get('[data-form-senha-nova]').trigger('submit');
    await flushPromises();
    expect(api.connect).toHaveBeenCalledWith({
      username: 'novo@x.com',
      password: 'nova',
    });
  });

  it('também não aceitou: o formulário fica aberto, com o aviso do bloqueio', async () => {
    api.connect.mockResolvedValue({ data: { payload: recusada() } });
    await montar();

    await wrapper.get('[data-campo-senha-nova]').setValue('errada');
    await wrapper.get('[data-form-senha-nova]').trigger('submit');
    await flushPromises();

    const destaque = wrapper.get('[data-senha-recusada]');
    expect(destaque.attributes('data-nivel')).toBe('de_novo');
    expect(destaque.attributes('data-aberto')).toBe('sim');
    expect(destaque.find('[data-aviso-bloqueio]').exists()).toBe(true);
    // A senha errada não fica no campo.
    expect(wrapper.get('[data-campo-senha-nova]').element.value).toBe('');
  });

  it('sem a contagem do servidor (antes do #3738): a 3ª recusa da visita também para as tentativas', async () => {
    api.connect.mockResolvedValue({ data: { payload: recusada() } });
    await montar();

    const tentar = async senha => {
      await wrapper.get('[data-campo-senha-nova]').setValue(senha);
      await wrapper.get('[data-form-senha-nova]').trigger('submit');
      await flushPromises();
    };
    await tentar('errada1');
    await tentar('errada2');

    const destaque = wrapper.get('[data-senha-recusada]');
    expect(destaque.attributes('data-nivel')).toBe('terceira');
    expect(destaque.find('[data-form-senha-nova]').exists()).toBe(false);
  });

  it('agente pausado: a frase não diz que ele parou de cotar nem promete que volta', async () => {
    api.getQuoteAgent.mockResolvedValue({
      data: { payload: lia({ enabled: false, status: 'paused' }) },
    });
    await montar();

    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.PAROU_SEM_AGENTE');
    expect(wrapper.get('[data-senha-recusada]').text()).toContain(
      'SENHA.MUDOU.TEXTO_SEM_AGENTE'
    );
  });

  it('parado: o cartão dos produtos não diz que o agente cota', async () => {
    await montar();

    expect(wrapper.find('[data-agente-cota]').exists()).toBe(false);
  });

  it('depois do "Já entrei no Aggilizador", a recusa seguinte trava de novo', async () => {
    api.getConnection.mockResolvedValue({
      data: { payload: recusada({ recusas_seguidas: 3 }) },
    });
    api.connect.mockResolvedValue({
      data: { payload: recusada({ recusas_seguidas: 4 }) },
    });
    await montar();

    await wrapper.get('[data-digitar-senha]').trigger('click');
    await wrapper.get('[data-campo-senha-nova]').setValue('errada');
    await wrapper.get('[data-form-senha-nova]').trigger('submit');
    await flushPromises();

    expect(wrapper.find('[data-form-senha-nova]').exists()).toBe(false);
    expect(wrapper.find('[data-digitar-senha]').exists()).toBe(true);
  });

  it('2 recusas seguidas no servidor: já abre no "também não aceitou"', async () => {
    api.getConnection.mockResolvedValue({
      data: { payload: recusada({ recusas_seguidas: 2 }) },
    });
    await montar();

    expect(wrapper.get('[data-senha-recusada]').attributes('data-nivel')).toBe(
      'de_novo'
    );
  });

  it('3 recusas seguidas: a tela para de oferecer a tentativa até a pessoa conferir no Aggilizador', async () => {
    api.getConnection.mockResolvedValue({
      data: { payload: recusada({ recusas_seguidas: 3 }) },
    });
    await montar();

    const destaque = wrapper.get('[data-senha-recusada]');
    expect(destaque.attributes('data-nivel')).toBe('terceira');
    expect(destaque.find('[data-form-senha-nova]').exists()).toBe(false);
    expect(destaque.get('[data-digitar-senha]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.SENHA.TERCEIRA.BOTAO'
    );
    // Quem cuida do Aggilizador é a própria pessoa: a saída é o suporte, não "quem cuida sabe".
    expect(destaque.find('[data-pedir-ajuda]').exists()).toBe(true);
    await destaque.get('[data-digitar-senha]').trigger('click');
    expect(wrapper.find('[data-form-senha-nova]').exists()).toBe(true);
    // Liberado, o texto diz o que fazer agora e avisa que a próxima recusa trava de novo.
    expect(wrapper.get('[data-senha-recusada]').text()).toContain(
      'SENHA.LIBERADO.TITULO'
    );
    expect(wrapper.find('[data-aviso-bloqueio]').exists()).toBe(true);
  });

  it('cancelar fecha o campo e deixa o botão para abrir de novo', async () => {
    await montar();

    await wrapper.get('[data-campo-senha-nova]').setValue('meio digitada');
    await wrapper.get('[data-cancelar-senha]').trigger('click');
    expect(wrapper.find('[data-form-senha-nova]').exists()).toBe(false);
    await wrapper.get('[data-digitar-senha]').trigger('click');
    expect(wrapper.get('[data-campo-senha-nova]').element.value).toBe('');
  });

  it('o envio não voltou duas vezes: a caixa de erro oferece o suporte', async () => {
    api.connect.mockRejectedValue(new Error('rede'));
    await montar();

    await wrapper.get('[data-campo-senha-nova]').setValue('nova');
    await wrapper.get('[data-form-senha-nova]').trigger('submit');
    await flushPromises();
    expect(wrapper.get('[data-erro-ao-trocar]').attributes('role')).toBe(
      'alert'
    );
    expect(wrapper.find('[data-erro-de-novo]').exists()).toBe(false);

    await wrapper.get('[data-form-senha-nova]').trigger('submit');
    await flushPromises();
    expect(wrapper.find('[data-erro-de-novo]').exists()).toBe(true);
    // Cancelar e abrir de novo começa limpo: sem o erro de antes.
    await wrapper.get('[data-cancelar-senha]').trigger('click');
    await wrapper.get('[data-digitar-senha]').trigger('click');
    expect(wrapper.find('[data-erro-ao-trocar]').exists()).toBe(false);
  });

  it('o envio não voltou e o servidor não recebeu: a senha fica no campo e a recusa antiga não vira "também não aceitou"', async () => {
    api.connect.mockRejectedValue(new Error('rede'));
    await montar();

    await wrapper.get('[data-campo-senha-nova]').setValue('nova');
    await wrapper.get('[data-form-senha-nova]').trigger('submit');
    await flushPromises();

    expect(wrapper.find('[data-erro-ao-trocar]').exists()).toBe(true);
    // Um problema por vez: a caixa do erro toma o lugar da explicação da recusa.
    expect(
      wrapper.get('[data-senha-recusada]').find('p[role="alert"]').exists()
    ).toBe(false);
    expect(wrapper.get('[data-campo-senha-nova]').element.value).toBe('nova');
    expect(wrapper.get('[data-senha-recusada]').attributes('data-nivel')).toBe(
      'mudou'
    );
  });

  it('nunca leu os produtos: o formulário da primeira vez, com o aviso, numa coluna só; em branco, o usuário fica o guardado', async () => {
    api.getConnection.mockResolvedValue({
      data: {
        payload: recusada({ last_capability_scan_at: null, capabilities: [] }),
      },
    });
    api.connect.mockResolvedValue({
      data: {
        payload: recusada({
          status: 'authenticating',
          failure: null,
          last_capability_scan_at: null,
        }),
      },
    });
    await montar();

    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.PRIMEIRA');
    expect(wrapper.find('[data-recusa-primeira]').exists()).toBe(true);
    expect(wrapper.find('[data-o-que-acontece]').exists()).toBe(false);
    // O usuário guardado aparece como linha, não como texto dentro do campo (parecia já preenchido).
    expect(wrapper.get('[data-usuario-guardado]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.SENHA.FORM.MESMO_USUARIO'
    );
    expect(wrapper.find('[data-campo-usuario]').exists()).toBe(false);

    await wrapper.get('[data-campo-senha]').setValue('nova');
    await wrapper.get('[data-form-primeira]').trigger('submit');
    await flushPromises();

    expect(api.connect).toHaveBeenCalledWith({
      username: undefined,
      password: 'nova',
    });
    // Na primeira vez, as etapas da conexão, não a "conferência da senha nova".
    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.CONECTANDO');
  });

  it('o envio não voltou mas o servidor recebeu: segue para as etapas e a senha não volta ao campo', async () => {
    vi.useFakeTimers();
    const nuncaLida = extra =>
      recusada({ last_capability_scan_at: null, capabilities: [], ...extra });
    api.getConnection
      .mockResolvedValueOnce({ data: { payload: nuncaLida() } })
      .mockResolvedValueOnce({
        data: { payload: nuncaLida({ status: 'authenticating' }) },
      })
      .mockResolvedValue({ data: { payload: nuncaLida() } });
    api.connect.mockRejectedValue(new Error('rede'));
    await montar();

    await wrapper.get('[data-campo-senha]').setValue('nova');
    await wrapper.get('[data-form-primeira]').trigger('submit');
    await flushPromises();
    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.CONECTANDO');

    // O Aggilizador recusou: o formulário volta, sem a senha de antes.
    await vi.advanceTimersByTimeAsync(3000);
    await flushPromises();
    expect(wrapper.get('[data-campo-senha]').element.value).toBe('');
    expect(
      wrapper.get('[data-corpo-primeira]').attributes('data-senha-recusada')
    ).toBe('de_novo');
  });

  it('nunca leu, 3 recusas: os campos só voltam depois de "Já entrei no Aggilizador"', async () => {
    api.getConnection.mockResolvedValue({
      data: {
        payload: recusada({
          last_capability_scan_at: null,
          recusas_seguidas: 3,
        }),
      },
    });
    await montar();

    expect(wrapper.find('[data-campo-senha]').exists()).toBe(false);
    expect(wrapper.find('[data-pedir-ajuda]').exists()).toBe(true);
    // Travada, o recado é o título do formulário: nada de "Entre com o acesso" nem caixa vermelha.
    expect(wrapper.find('[data-recusa-primeira]').exists()).toBe(false);
    expect(wrapper.get('[data-titulo-recusa]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.SENHA.PRIMEIRA.TERCEIRA_TITULO'
    );
    await wrapper.get('[data-ja-conferi]').trigger('click');
    expect(wrapper.find('[data-campo-senha]').exists()).toBe(true);
    expect(wrapper.find('[data-aviso-bloqueio]').exists()).toBe(true);
    // Liberado, a instrução vira o título do formulário: um título só, sem a caixa vermelha.
    expect(wrapper.find('[data-recusa-primeira]').exists()).toBe(false);
    expect(wrapper.get('[data-titulo-recusa]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.SENHA.LIBERADO.TITULO'
    );
    // Com o campo do usuário aberto, o título pede o acesso inteiro.
    await wrapper.get('[data-usuario-mudou]').trigger('click');
    expect(wrapper.get('[data-titulo-recusa]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.SENHA.LIBERADO.TITULO_ACESSO'
    );
  });

  it('senha com espaço no fim: avisa embaixo do campo, ligado ao campo para o leitor de tela', async () => {
    api.getConnection.mockResolvedValue({
      data: {
        payload: recusada({ last_capability_scan_at: null, capabilities: [] }),
      },
    });
    await montar();

    const campo = wrapper.get('[data-campo-senha]');
    await campo.setValue('certa ');
    const aviso = wrapper.get('[data-senha-com-espaco]');
    expect(campo.attributes('aria-describedby')).toContain(
      aviso.attributes('id')
    );
    await campo.setValue('certa');
    expect(wrapper.find('[data-senha-com-espaco]').exists()).toBe(false);
  });

  it('o envio não voltou e o servidor já contou a 3ª recusa: o cartão travado fica, com "Já testei" e o suporte', async () => {
    const nuncaLida = extra =>
      recusada({ last_capability_scan_at: null, capabilities: [], ...extra });
    api.getConnection
      .mockResolvedValueOnce({
        data: { payload: nuncaLida({ recusas_seguidas: 2 }) },
      })
      .mockResolvedValue({
        data: { payload: nuncaLida({ recusas_seguidas: 3 }) },
      });
    api.connect.mockRejectedValue(new Error('rede'));
    await montar();

    await wrapper.get('[data-campo-senha]').setValue('errada');
    await wrapper.get('[data-form-primeira]').trigger('submit');
    await flushPromises();

    expect(wrapper.find('[data-erro-ao-conectar]').exists()).toBe(false);
    expect(wrapper.find('[data-ja-conferi]').exists()).toBe(true);
    expect(wrapper.find('[data-pedir-ajuda]').exists()).toBe(true);
  });

  it('primeira conexão recusada: "Trocar o usuário" abre com o usuário digitado nesta visita, para corrigir', async () => {
    api.getConnection.mockResolvedValue({
      data: { payload: nuncaConectou() },
    });
    api.connect.mockResolvedValue({
      data: {
        payload: recusada({
          last_capability_scan_at: null,
          capabilities: [],
          username_hint: 'co*************@x.com',
        }),
      },
    });
    await montar();

    await wrapper.get('[data-campo-usuario]').setValue('corretora@x.com');
    await wrapper.get('[data-campo-senha]').setValue('errada');
    await wrapper.get('[data-form-primeira]').trigger('submit');
    await flushPromises();

    expect(wrapper.find('[data-recusa-primeira]').exists()).toBe(true);
    expect(wrapper.find('[data-usuario-guardado]').exists()).toBe(true);
    await wrapper.get('[data-usuario-mudou]').trigger('click');
    expect(wrapper.get('[data-campo-usuario]').element.value).toBe(
      'corretora@x.com'
    );
  });

  it('nunca leu, o usuário também estava errado: "Trocar o usuário" abre o campo e manda os dois', async () => {
    api.getConnection.mockResolvedValue({
      data: {
        payload: recusada({ last_capability_scan_at: null, capabilities: [] }),
      },
    });
    api.connect.mockResolvedValue({
      data: {
        payload: recusada({
          status: 'authenticating',
          failure: null,
          last_capability_scan_at: null,
        }),
      },
    });
    await montar();

    await wrapper.get('[data-usuario-mudou]').trigger('click');
    await wrapper.get('[data-campo-senha]').setValue('nova');
    await wrapper.get('[data-form-primeira]').trigger('submit');
    expect(api.connect).not.toHaveBeenCalled();

    await wrapper.get('[data-campo-usuario]').setValue('outro@x.com');
    await wrapper.get('[data-form-primeira]').trigger('submit');
    await flushPromises();
    expect(api.connect).toHaveBeenCalledWith({
      username: 'outro@x.com',
      password: 'nova',
    });
  });

  it('quem só vê: o recado para quem cuida trocar a senha, com a lista parada', async () => {
    permissoes.insurance_manage = false;
    await montar();

    expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
    expect(wrapper.find('[data-form-senha-nova]').exists()).toBe(false);
    expect(wrapper.get('[data-titulo-da-falha]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.FALHA.SENHA_SO_VE.TITULO'
    );
    expect(wrapper.find('[data-recado-para-quem-cuida]').exists()).toBe(true);
    expect(wrapper.get('[data-corpo-pronta]').attributes('data-parado')).toBe(
      'sim'
    );
    expect(wrapper.find('[data-abrir-desconectar]').exists()).toBe(false);
  });
});

describe('Conexão: as falhas, o Desconectar e os detalhes (#3703 PR 3 e 5)', () => {
  const haHoras = horas =>
    new Date(Date.now() - horas * 60 * 60 * 1000).toISOString();
  const com = extra => ({ data: { payload: pronta(extra) } });

  beforeEach(() => {
    vi.clearAllMocks();
    rota.query = {};
    loja.state.email = '';
    loja.state.pessoas = [];
    permissoes.insurance_manage = true;
    permissoes.autonomia_manage = true;
    api.getConnection.mockResolvedValue(com());
    api.getQuoteAgent.mockResolvedValue({ data: { payload: lia() } });
  });

  afterEach(() => {
    wrapper?.unmount();
  });

  it('nenhuma falha cai na aba antiga', async () => {
    const falhas = [
      { status: 'offline', failure: { cause: 'portal_timeout' } },
      { status: 'degraded', failure: { cause: 'session_lost' } },
      {
        status: 'degraded',
        failure: { cause: 'misconfigured', actor: 'autonomia' },
      },
      { status: 'human_required' },
      { status: 'auth_required' },
      { status: 'degraded' },
      // Um status que o servidor ainda vai criar: a falha genérica, com o suporte, nunca a aba antiga.
      { status: 'status_que_nao_existe_ainda' },
    ];
    // Uma montagem por vez: a conexão é compartilhada pela página inteira.
    // eslint-disable-next-line no-restricted-syntax
    for (const falha of falhas) {
      api.getConnection.mockResolvedValue(com(falha));
      // eslint-disable-next-line no-await-in-loop
      await montar();
      expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
      expect(wrapper.find('[data-destaque-da-falha]').exists()).toBe(true);
      expect(wrapper.find('[data-detalhes-para-o-suporte]').exists()).toBe(
        true
      );
      wrapper.unmount();
    }
    wrapper = null;
  });

  it('Aggilizador fora há pouco: "volta sozinha", sem botão; passadas 2 horas, o suporte como passo principal', async () => {
    api.getConnection.mockResolvedValue(
      com({
        status: 'offline',
        failure: { cause: 'portal_unavailable', actor: 'nobody' },
        fora_desde: haHoras(1),
      })
    );
    await montar();
    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.FALHA.TOPO.VOLTA');
    expect(wrapper.get('[data-titulo-da-falha]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.FALHA.AGGER_FORA.TITULO'
    );
    expect(
      wrapper.find('[data-destaque-da-falha] [data-pedir-ajuda]').exists()
    ).toBe(false);
    wrapper.unmount();

    api.getConnection.mockResolvedValue(
      com({
        status: 'offline',
        failure: { cause: 'portal_unavailable', actor: 'nobody' },
        fora_desde: haHoras(3),
      })
    );
    await montar();
    expect(wrapper.get('[data-titulo-da-falha]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.FALHA.DEMORANDO.TITULO'
    );
    expect(
      wrapper.find('[data-destaque-da-falha] [data-pedir-ajuda]').exists()
    ).toBe(true);
  });

  it('causa nossa: sem o aviso automático, o suporte é o passo; com a equipe avisada, a tela diz que já está com ela', async () => {
    const nossa = extra =>
      com({
        status: 'degraded',
        failure: { cause: 'integration_outdated', actor: 'autonomia' },
        fora_desde: haHoras(1),
        ...extra,
      });
    api.getConnection.mockResolvedValue(nossa());
    await montar();
    expect(wrapper.get('[data-titulo-da-falha]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.FALHA.SUPORTE.TITULO'
    );
    expect(wrapper.get('[data-rodape-da-falha]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.FALHA.SUPORTE.RODAPE_CENTRAL'
    );
    await wrapper
      .get('[data-destaque-da-falha] [data-pedir-ajuda]')
      .trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'central_de_ajuda',
      params: { accountId: '7' },
    });
    wrapper.unmount();

    api.getConnection.mockResolvedValue(nossa({ equipe_avisada: true }));
    await montar();
    expect(wrapper.get('[data-titulo-da-falha]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.FALHA.SUPORTE.AVISADA_TITULO'
    );
    expect(
      wrapper.get('[data-estado-da-conexao]').attributes('data-estado')
    ).toBe('conserto_nosso');
  });

  const bloqueada = extra =>
    com({
      status: 'offline',
      failure: { cause: 'access_blocked', actor: 'autonomia' },
      fora_desde: haHoras(1),
      ...extra,
    });

  it('o Aggilizador não deixa a plataforma entrar: já está com o suporte, mesmo sem o aviso automático', async () => {
    api.getConnection.mockResolvedValue(bloqueada({ equipe_avisada: false }));
    await montar();
    expect(wrapper.get('[data-titulo-da-falha]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.FALHA.SUPORTE.RECUSA_TITULO'
    );
    expect(wrapper.text()).toContain('FALHA.SUPORTE.RECUSA_TEXTO');
    expect(wrapper.text()).toContain('FALHA.SELO.COM_O_SUPORTE');
    expect(wrapper.text()).not.toContain('FALHA.SUPORTE.RODAPE_CENTRAL');
  });

  it('quem nunca conectou não lê que parou, nem que a senha está certa', async () => {
    api.getConnection.mockResolvedValue(
      bloqueada({ last_capability_scan_at: null })
    );
    await montar();
    expect(wrapper.text()).toContain('FALHA.SUPORTE.RECUSA_TEXTO_PRIMEIRA');
    expect(wrapper.text()).toContain('FALHA.TOPO.SO_VE_PRIMEIRA');
  });

  it('recusou sem motivo: o formulário fechado, com "Digitar o acesso de novo" e o suporte ao lado', async () => {
    api.getConnection.mockResolvedValue(com({ status: 'auth_required' }));
    await montar();
    expect(wrapper.get('[data-senha-recusada]').attributes('data-aberto')).toBe(
      'nao'
    );
    expect(wrapper.find('[data-pedir-ajuda]').exists()).toBe(true);
    await wrapper.get('[data-digitar-senha]').trigger('click');
    expect(wrapper.find('[data-form-senha-nova]').exists()).toBe(true);
  });

  it('tela de espera: a conexão é relida a cada minuto e, quando volta, a tela muda sozinha', async () => {
    vi.useFakeTimers({ toFake: ['setInterval', 'clearInterval'] });
    api.getConnection.mockResolvedValue(
      com({
        status: 'offline',
        failure: { cause: 'portal_unavailable', actor: 'nobody' },
        fora_desde: haHoras(1),
      })
    );
    await montar();
    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.FALHA.TOPO.VOLTA');

    api.getConnection.mockResolvedValue(com());
    await vi.advanceTimersByTimeAsync(60 * 1000);
    await flushPromises();
    expect(frase()).toBe('INSURANCE.AGENTE_NOVO.TOPO.COTANDO');
    vi.useRealTimers();
  });

  it('"Já liberei" na primeira conexão: entrou, e a leitura dos produtos começa na hora', async () => {
    api.getConnection.mockResolvedValue(
      com({
        status: 'auth_required',
        failure: { cause: 'sessions_full', actor: 'broker' },
        last_capability_scan_at: null,
        capabilities: [],
      })
    );
    api.reconnect.mockResolvedValue(
      com({ last_capability_scan_at: null, capabilities: [] })
    );
    api.rescan.mockResolvedValue(
      com({
        status: 'discovering',
        last_capability_scan_at: null,
        capabilities: [],
      })
    );
    await montar();
    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.FALHA.TOPO.FALTA_VAGA');

    await wrapper.get('[data-tentar-agora]').trigger('click');
    await flushPromises();
    expect(api.rescan).toHaveBeenCalledTimes(1);
    expect(wrapper.find('[data-corpo-conectando]').exists()).toBe(true);
    expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
  });

  it('desconectar pede confirmação, diz o que se perde e, confirmado, volta à primeira vez', async () => {
    api.removeConnection.mockResolvedValue({
      data: { payload: nuncaConectou() },
    });
    await montar();

    await wrapper.get('[data-abrir-desconectar]').trigger('click');
    await flushPromises();
    const dialogo = wrapper.get('[data-dialogo-desconectar]');
    expect(dialogo.find('[data-trocou-a-senha]').exists()).toBe(true);
    expect(dialogo.text()).toContain(
      'INSURANCE.CONEXAO_NOVA.FALHA.DESCONECTAR.CARTEIRA'
    );
    expect(api.removeConnection).not.toHaveBeenCalled();

    await wrapper.get('[data-confirmar-desconectar]').trigger('click');
    await flushPromises();
    expect(api.removeConnection).toHaveBeenCalledTimes(1);
    expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.TOPO.PRIMEIRA');
    expect(wrapper.find('[data-form-primeira]').exists()).toBe(true);
  });

  it('desconectar sem resposta: nada muda e a tela diz que a conexão continua', async () => {
    api.removeConnection.mockRejectedValue(new Error('rede'));
    await montar();
    await wrapper.get('[data-abrir-desconectar]').trigger('click');
    await flushPromises();
    await wrapper.get('[data-confirmar-desconectar]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-erro-ao-desconectar]').exists()).toBe(true);
    expect(wrapper.find('[data-corpo-pronta]').exists()).toBe(true);
  });

  it('"Trocou a senha?" no Desconectar abre a senha nova no topo, sem desconectar', async () => {
    await montar();
    await wrapper.get('[data-abrir-desconectar]').trigger('click');
    await flushPromises();
    await wrapper.get('[data-digitar-senha-nova]').trigger('click');
    await flushPromises();

    expect(api.removeConnection).not.toHaveBeenCalled();
    expect(wrapper.find('[data-senha-voluntaria]').exists()).toBe(true);
    expect(wrapper.find('[data-form-senha-nova]').exists()).toBe(true);

    await wrapper.get('[data-cancelar-senha]').trigger('click');
    expect(wrapper.find('[data-senha-voluntaria]').exists()).toBe(false);
  });

  it('detalhes para o suporte: fechados, com as camadas e o código do problema', async () => {
    api.getConnection.mockResolvedValue(
      com({
        status: 'degraded',
        failure: { cause: 'session_lost', actor: 'nobody' },
        fora_desde: haHoras(1),
        layers: { runtime: 'ok', platform_auth: 'failed', risk: 'qualquer' },
      })
    );
    await montar();
    const detalhes = wrapper.get('[data-detalhes-para-o-suporte]');
    expect(detalhes.element.open).toBe(false);
    expect(detalhes.findAll('[data-camada]')).toHaveLength(6);
    expect(detalhes.get('[data-codigos-do-suporte]').text()).toContain(
      'INSURANCE.CONEXAO_NOVA.FALHA.DETALHES.PROBLEMA'
    );
  });

  it('detalhes para o suporte: "Copiar os detalhes" leva as linhas e os códigos; sem cópia, diz o outro jeito', async () => {
    api.getConnection.mockResolvedValue(
      com({
        status: 'degraded',
        failure: { cause: 'session_lost', actor: 'nobody' },
        fora_desde: haHoras(1),
      })
    );
    await montar();
    await wrapper.get('[data-copiar-detalhes]').trigger('click');
    await flushPromises();
    const copiado = copiarTexto.mock.calls[0][0];
    expect(copiado).toContain('INSURANCE.CONEXAO_NOVA.FALHA.DETALHES.RUNTIME');
    expect(copiado).toContain('INSURANCE.CONEXAO_NOVA.FALHA.DETALHES.PROBLEMA');
    expect(wrapper.get('[data-detalhes-copiados]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.FALHA.DETALHES.COPIADO'
    );

    copiarTexto.mockRejectedValueOnce(new Error('bloqueado'));
    await wrapper.get('[data-copiar-detalhes]').trigger('click');
    await flushPromises();
    expect(wrapper.get('[data-detalhes-copiados]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.FALHA.DETALHES.NAO_COPIOU'
    );
  });

  it('primeira conexão com o Aggilizador fora: selo "Conectando" e a linha diz a última tentativa', async () => {
    api.getConnection.mockResolvedValue(
      com({
        status: 'offline',
        failure: { cause: 'portal_unavailable', actor: 'nobody' },
        fora_desde: haHoras(3),
        last_capability_scan_at: null,
        last_healthcheck_at: haHoras(0.1),
      })
    );
    await montar();
    expect(wrapper.get('[data-topo-selo]').text()).toBe(
      'INSURANCE.CONEXAO_NOVA.SELO.CONECTANDO'
    );
    expect(wrapper.get('[data-estado-da-conexao]').text()).toContain(
      'INSURANCE.CONEXAO_NOVA.FALHA.ESTADO.TENTOU'
    );
  });

  it('quem só vê: sem Desconectar, com os detalhes', async () => {
    permissoes.insurance_manage = false;
    await montar();
    expect(wrapper.find('[data-abrir-desconectar]').exists()).toBe(false);
    expect(wrapper.find('[data-detalhes-para-o-suporte]').exists()).toBe(true);
  });

  describe('?acao=senha (o "Digitar a senha nova" da aba Agente)', () => {
    it('conexão pronta: abre a senha nova já no campo e tira o parâmetro do endereço', async () => {
      rota.query = { aba: 'conexao', acao: 'senha' };
      await montar({ attachTo: document.body });

      expect(wrapper.find('[data-senha-voluntaria]').exists()).toBe(true);
      expect(wrapper.find('[data-form-senha-nova]').exists()).toBe(true);
      // O foco está no campo da senha: a pessoa digita sem tocar em nada.
      expect(document.activeElement?.type).toBe('password');
      expect(replace).toHaveBeenCalledWith({ query: { aba: 'conexao' } });
      wrapper.unmount();
    });

    it('recusou sem motivo, com a aba já aberta: o endereço com ?acao=senha abre o formulário', async () => {
      api.getConnection.mockResolvedValue(com({ status: 'auth_required' }));
      rota.query = reactive({});
      await montar();
      expect(wrapper.find('[data-form-senha-nova]').exists()).toBe(false);

      rota.query.acao = 'senha';
      await flushPromises();
      expect(wrapper.find('[data-form-senha-nova]').exists()).toBe(true);
    });

    it('recusou sem motivo: o formulário, que começa fechado, já vem aberto', async () => {
      rota.query = { acao: 'senha' };
      api.getConnection.mockResolvedValue(com({ status: 'auth_required' }));
      await montar();

      expect(wrapper.find('[data-form-senha-nova]').exists()).toBe(true);
      expect(wrapper.find('[data-digitar-senha]').exists()).toBe(false);
    });

    it('3ª recusa: o formulário continua fechado até "Já testei" (decisão 10)', async () => {
      rota.query = { acao: 'senha' };
      api.getConnection.mockResolvedValue(
        com({
          status: 'auth_required',
          failure: { cause: 'credential_rejected', actor: 'broker' },
          recusas_seguidas: 3,
        })
      );
      await montar();

      expect(wrapper.find('[data-form-senha-nova]').exists()).toBe(false);
    });

    it('quem só vê, ou estado sem troca de senha: ignora o parâmetro, sem erro', async () => {
      rota.query = { acao: 'senha' };
      permissoes.insurance_manage = false;
      await montar();
      expect(wrapper.find('[data-form-senha-nova]').exists()).toBe(false);
      expect(replace).toHaveBeenCalledWith({ query: {} });

      wrapper.unmount();
      replace.mockClear();
      rota.query = { acao: 'senha' };
      permissoes.insurance_manage = true;
      api.getConnection.mockResolvedValue(
        com({
          status: 'offline',
          failure: { cause: 'portal_unavailable', actor: 'nobody' },
          fora_desde: haHoras(1),
        })
      );
      await montar();
      expect(wrapper.find('[data-form-senha-nova]').exists()).toBe(false);
      expect(frase()).toBe('INSURANCE.CONEXAO_NOVA.FALHA.TOPO.VOLTA');
    });
  });
});

describe('usuarioCurto', () => {
  it('a fileira de asteriscos vira três pontos e o resto fica', () => {
    expect(usuarioCurto('co***********@exemplo.com.br')).toBe(
      'co•••@exemplo.com.br'
    );
    expect(usuarioCurto('co*************')).toBe('co•••');
    expect(usuarioCurto('sem-mascara')).toBe('sem-mascara');
    expect(usuarioCurto(null)).toBe('');
  });
});

describe('quando', () => {
  const t = (chave, valores) => `${chave} ${JSON.stringify(valores)}`;
  const agora = new Date(2026, 11, 11, 15, 0);

  it('hoje diz "hoje às", outro dia diz o dia e o mês', () => {
    expect(
      quando(t, new Date(2026, 11, 11, 12, 5).toISOString(), agora)
    ).toContain('QUANDO.HOJE');
    expect(
      quando(t, new Date(2026, 11, 1, 10, 35).toISOString(), agora)
    ).toContain('"d":"01","mes":"12"');
  });

  it('sem data ou com data inválida, nada', () => {
    expect(quando(t, null, agora)).toBe('');
    expect(quando(t, 'não é data', agora)).toBe('');
  });
});
