/* eslint-disable vue/one-component-per-file -- a página e os stubs do teste vivem aqui */
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { defineComponent, h, onMounted } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import TopoDoAgente from './TopoDoAgente.vue';
import CorpoDoAgente from './CorpoDoAgente.vue';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';
import { problemasDoAgente, situacaoDaConexao } from './situacaoDoAgente';
import { usePlanoDaCotacao } from '../plano/usePlanoDaCotacao';

// #3704 PR 3/4 — com a flag ligada, nenhum estado do agente que existe cai na aba antiga: sem canal, em pausa,
// conexão parada (cada causa) e sem produto, cada um com o passo que resolve, ou o recado para quem só vê.
const api = vi.hoisted(() => ({
  getQuoteAgent: vi.fn(),
  getMeasurement: vi.fn(),
  getConnection: vi.fn(),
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
const alerta = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', () => ({ useAlert: alerta }));
const pessoas = vi.hoisted(() => ({ lista: [] }));
const despachar = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return {
    useMapGetter: chave =>
      computed(() => (chave === 'agents/getAgents' ? pessoas.lista : false)),
    useStore: () => ({ dispatch: despachar }),
  };
});
const copiar = vi.hoisted(() => vi.fn());
vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: copiar }));

const push = vi.hoisted(() => vi.fn());
vi.mock('vue-router', () => ({
  useRouter: () => ({ push }),
  useRoute: () => ({ params: { accountId: '7' } }),
}));

const lia = {
  id: 9,
  name: 'Lia',
  agent_type: 'insurance_quote',
  enabled: true,
  status: 'active',
  tem_onde_trabalhar: true,
  specialists: [{ slug: 'cotacao_auto', name: 'Automóvel' }],
  channels: [{ id: 3, name: 'WhatsApp Vendas' }],
  cotacao: { nome_corretora: 'Corretora Exemplo' },
};
const semCanal = {
  ...lia,
  tem_onde_trabalhar: false,
  enabled: false,
  status: 'paused',
  channels: [],
};
const pausada = { ...lia, enabled: false, status: 'paused' };

const Pagina = defineComponent({
  setup: () => {
    const { carregar } = useAgenteDaCotacao();
    onMounted(carregar);
    return () => h('div', [h(TopoDoAgente), h(CorpoDoAgente)]);
  },
});

const montar = async ({
  agente = lia,
  conexao = { status: 'ready' },
  noCorpo = false,
} = {}) => {
  api.getQuoteAgent.mockResolvedValue({ data: { payload: agente } });
  if (conexao instanceof Error) api.getConnection.mockRejectedValue(conexao);
  else api.getConnection.mockResolvedValue({ data: { payload: conexao } });
  const wrapper = mount(Pagina, {
    attachTo: noCorpo ? document.body : undefined,
    global: {
      stubs: {
        RouterLink: { template: '<a><slot /></a>' },
        InsuranceAgentTab: { template: '<div data-aba-antiga />' },
        CotacaoNaPagina: {
          props: ['semPermissao', 'podeGerenciar'],
          template: '<section data-como-atende>{{ semPermissao }}</section>',
        },
        GavetaDaCotacao: true,
        OndeAtendeNaCotacao: {
          props: ['modo'],
          emits: ['pronto', 'fechar'],
          template: '<div data-onde-atende-na-cotacao :data-modo="modo" />',
        },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const P = 'INSURANCE.AGENTE_NOVO.PROBLEMA';
const titulo = w => w.get('[data-titulo-da-tela]').text();
const selo = w => w.get('[data-topo-selo]');
const destaque = w => w.get('[data-destaque-do-agente]');

describe('situacaoDaConexao: a causa decide antes do status', () => {
  it.each([
    [null, 'nao_lida'],
    [{ status: 'ready' }, 'pronta'],
    [{ status: 'degraded' }, 'suporte'],
    [{ status: 'discovering', last_capability_scan_at: 'x' }, 'pronta'],
    [{ status: 'discovering' }, 'conectando'],
    [{ status: 'authenticating' }, 'conectando'],
    [{ status: 'not_configured' }, 'sem_conexao'],
    [
      { status: 'auth_required', failure: { cause: 'credential_rejected' } },
      'senha',
    ],
    [{ status: 'offline', failure: { cause: 'sessions_full' } }, 'vagas'],
    [{ status: 'offline', failure: { cause: 'session_lost' } }, 'caiu'],
    [{ status: 'offline', failure: { cause: 'portal_timeout' } }, 'fora'],
    [{ status: 'offline', failure: { cause: 'access_blocked' } }, 'bloqueado'],
    [{ status: 'offline' }, 'fora'],
    [{ status: 'auth_required' }, 'recusou'],
    [{ status: 'human_required' }, 'suporte'],
    [{ status: 'ready', failure: { cause: 'misconfigured' } }, 'suporte'],
  ])('%j → %s', (dados, esperado) => {
    expect(situacaoDaConexao(dados)).toBe(esperado);
  });
});

describe('problemasDoAgente: a ordem da decisão 5', () => {
  it('sem canal vem antes de tudo, e o agente sem canal (sempre parado) não conta como em pausa', () => {
    expect(
      problemasDoAgente({ agente: semCanal, produtos: [], conexao: 'senha' })
    ).toEqual(['sem_canal', 'conexao', 'sem_produto']);
  });
  it('em pausa vem antes da conexão', () => {
    expect(
      problemasDoAgente({ agente: pausada, produtos: [1], conexao: 'fora' })
    ).toEqual(['pausado', 'conexao']);
  });
  it('sem nenhum problema, lista vazia (cotando)', () => {
    expect(
      problemasDoAgente({ agente: lia, produtos: [1], conexao: 'pronta' })
    ).toEqual([]);
  });
});

describe('Agente de Cotação: nenhum estado na tela antiga', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    permissoes.insurance_manage = true;
    permissoes.autonomia_manage = true;
    pessoas.lista = [];
    despachar.mockResolvedValue();
    api.getMeasurement.mockResolvedValue({ data: { payload: { quotes: 3 } } });
  });

  it.each([
    ['sem canal', { agente: semCanal }],
    ['em pausa', { agente: pausada }],
    [
      'senha recusada',
      {
        conexao: {
          status: 'auth_required',
          failure: { cause: 'credential_rejected' },
        },
      },
    ],
    ['Aggilizador fora', { conexao: { status: 'offline' } }],
    ['sem conexão', { conexao: { status: 'not_configured' } }],
    ['conectando', { conexao: { status: 'provisioning' } }],
    ['conexão não lida', { conexao: new Error('rede') }],
    ['sem produto', { agente: { ...lia, specialists: [] } }],
  ])(
    '%s: o topo diz o problema com um passo, e a aba antiga não aparece',
    async (_c, caso) => {
      const wrapper = await montar(caso);
      expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
      expect(wrapper.find('[data-destaque-do-agente]').exists()).toBe(true);
      expect(selo(wrapper).attributes('data-tom')).not.toBe('ok');
      expect(wrapper.find('[data-como-esta-indo]').exists()).toBe(false);
    }
  );

  it('sem canal: "Escolher onde atende" abre a gaveta aqui, em começar a atender; ao terminar, relê o agente', async () => {
    const wrapper = await montar({ agente: semCanal });

    expect(titulo(wrapper)).toBe(`${P}.FRASE.SEM_CANAL`);
    expect(selo(wrapper).text()).toBe(`${P}.SELO.FALTA_UM`);
    expect(wrapper.get('[data-o-que-cota] h2').text()).toBe(`${P}.COTA.VAI`);
    expect(wrapper.find('[data-rodape-do-agente]').exists()).toBe(false);

    await destaque(wrapper).get('[data-destaque-botao]').trigger('click');
    const gaveta = wrapper.get('[data-onde-atende-na-cotacao]');
    expect(gaveta.attributes('data-modo')).toBe('voltar');
    expect(push).not.toHaveBeenCalled();

    api.getQuoteAgent.mockResolvedValue({ data: { payload: lia } });
    wrapper.findComponent('[data-onde-atende-na-cotacao]').vm.$emit('pronto');
    await flushPromises();
    expect(selo(wrapper).attributes('data-tom')).toBe('ok');
  });

  it('sem canal e sem o Aggilizador: "Faltam 2 passos", e o topo já diz os dois (sem aviso repetido)', async () => {
    const wrapper = await montar({
      agente: semCanal,
      conexao: { status: 'not_configured' },
    });
    expect(selo(wrapper).text()).toBe(`${P}.SELO.FALTAM_DOIS`);
    expect(destaque(wrapper).text()).toContain(
      `${P}.SEM_CANAL.TEXTO_SEM_CONEXAO`
    );
    expect(wrapper.find('[data-aviso-do-agente]').exists()).toBe(false);
  });

  it('sem canal e sem o Aggilizador, quem só vê: o topo fala do canal e o Aggilizador vem como aviso', async () => {
    permissoes.autonomia_manage = false;
    const wrapper = await montar({
      agente: semCanal,
      conexao: { status: 'not_configured' },
    });
    expect(destaque(wrapper).text()).toContain(`${P}.SEM_CANAL.TEXTO_SO_VE`);
    expect(wrapper.find('[data-aviso="conexao-sem_conexao"]').exists()).toBe(
      true
    );
  });

  it('sem canal, sem a permissão de agentes: o recado para quem administra, pelo nome, com copiar', async () => {
    permissoes.autonomia_manage = false;
    pessoas.lista = [
      { role: 'administrator', name: 'Ana Souza' },
      { role: 'agent', name: 'Caio' },
    ];
    copiar.mockResolvedValue();
    const wrapper = await montar({ agente: semCanal });

    expect(wrapper.find('[data-destaque-botao]').exists()).toBe(false);
    expect(destaque(wrapper).text()).toContain(`${P}.SEM_CANAL.TEXTO_SO_VE`);
    expect(wrapper.get('[data-recado]').text()).toContain(`${P}.RECADO.QUEM`);
    expect(wrapper.get('[data-recado-texto]').text()).toBe(
      `${P}.SEM_CANAL.RECADO`
    );
    await wrapper.get('[data-copiar-recado]').trigger('click');
    await flushPromises();
    expect(copiar).toHaveBeenCalledWith(`${P}.SEM_CANAL.RECADO`);
    expect(wrapper.find('[data-recado-copiado]').exists()).toBe(true);
  });

  it('a cópia falhou: não diz que copiou, e o recado fica selecionado para copiar à mão', async () => {
    permissoes.autonomia_manage = false;
    copiar.mockRejectedValue(new Error('negado'));
    const wrapper = await montar({ agente: semCanal });
    await wrapper.get('[data-copiar-recado]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-recado-copiado]').exists()).toBe(false);
    expect(wrapper.find('[data-recado-nao-copiou]').exists()).toBe(true);
  });

  it('em pausa: "Voltar a atender no canal" religa ali mesmo, sem gaveta; o canal não se repete no topo', async () => {
    const wrapper = await montar({ agente: pausada });

    expect(titulo(wrapper)).toBe(`${P}.FRASE.PAUSA`);
    expect(wrapper.get('[data-topo-apoio]').text()).not.toContain(
      'WhatsApp Vendas'
    );
    expect(destaque(wrapper).text()).toContain(`${P}.PAUSA.TITULO_CANAL`);
    expect(destaque(wrapper).text()).toContain(`${P}.PAUSA.DE_PROPOSITO`);
    expect(wrapper.get('[data-rodape-do-agente]').text()).toContain(
      `${P}.RODAPE_PAUSA`
    );
    const botao = destaque(wrapper).get('[data-destaque-botao]');
    expect(botao.text()).toBe(`${P}.PAUSA.BOTAO_CANAL`);
    await botao.trigger('click');
    await flushPromises();
    // Liga o agente que já está no canal (conectar de novo seria recusado: o vínculo existe), como a gaveta.
    expect(despachar).toHaveBeenCalledWith('autonomiaAgents/update', {
      id: 9,
      enabled: true,
      status: 'active',
    });
    expect(api.getQuoteAgent).toHaveBeenCalledTimes(2);
    expect(alerta).toHaveBeenCalledWith(`${P}.PAUSA.VOLTOU`);
    expect(wrapper.find('[data-onde-atende-na-cotacao]').exists()).toBe(false);
  });

  it('em pausa em dois canais: religa direto sem nomear só o primeiro', async () => {
    const wrapper = await montar({
      agente: {
        ...pausada,
        channels: [
          { id: 3, name: 'WhatsApp Vendas' },
          { id: 4, name: 'Instagram' },
        ],
      },
    });
    expect(destaque(wrapper).text()).toContain(`${P}.PAUSA.TITULO`);
    const botao = destaque(wrapper).get('[data-destaque-botao]');
    expect(botao.text()).toBe(`${P}.PAUSA.BOTAO`);
    await botao.trigger('click');
    await flushPromises();
    expect(despachar).toHaveBeenCalledWith('autonomiaAgents/update', {
      id: 9,
      enabled: true,
      status: 'active',
    });
    expect(alerta).toHaveBeenCalledWith(`${P}.PAUSA.VOLTOU_GERAL`);
  });

  it('em pausa: depois de religar, o foco vai para o título do topo (o botão em foco sumiu)', async () => {
    const wrapper = await montar({ agente: pausada, noCorpo: true });
    api.getQuoteAgent.mockResolvedValue({ data: { payload: lia } });
    await destaque(wrapper).get('[data-destaque-botao]').trigger('click');
    await flushPromises();
    expect(titulo(wrapper)).toBe('INSURANCE.AGENTE_NOVO.TOPO.COTANDO');
    expect(document.activeElement?.tagName).toBe('H1');
    wrapper.unmount();
  });

  it('em pausa: "Mudar onde atende" abre a gaveta no modo voltar', async () => {
    const wrapper = await montar({ agente: pausada });
    await destaque(wrapper).get('[data-destaque-mudar]').trigger('click');
    expect(
      wrapper.get('[data-onde-atende-na-cotacao]').attributes('data-modo')
    ).toBe('voltar');
  });

  it('em pausa: o religar falhou; diz o motivo do servidor e deixa tentar de novo ou mudar', async () => {
    const wrapper = await montar({ agente: pausada });
    despachar.mockRejectedValueOnce({
      response: { status: 422, data: { message: 'Canal desconectado' } },
    });
    await destaque(wrapper).get('[data-destaque-botao]').trigger('click');
    await flushPromises();
    expect(wrapper.get('[data-destaque-voltar-falhou]').text()).toBe(
      'Canal desconectado'
    );
    expect(alerta).not.toHaveBeenCalled();
    expect(wrapper.find('[data-destaque-mudar]').exists()).toBe(true);

    despachar.mockRejectedValueOnce(new Error('rede'));
    await destaque(wrapper).get('[data-destaque-botao]').trigger('click');
    await flushPromises();
    expect(wrapper.get('[data-destaque-voltar-falhou]').text()).toBe(
      `${P}.PAUSA.ERRO`
    );
  });

  it('em pausa sem canal conhecido: "Voltar a atender" abre a gaveta, sem "Mudar"', async () => {
    const wrapper = await montar({ agente: { ...pausada, channels: [] } });
    expect(wrapper.find('[data-destaque-mudar]').exists()).toBe(false);
    await destaque(wrapper).get('[data-destaque-botao]').trigger('click');
    expect(despachar).not.toHaveBeenCalledWith(
      'autonomiaAgents/update',
      expect.anything()
    );
    expect(
      wrapper.get('[data-onde-atende-na-cotacao]').attributes('data-modo')
    ).toBe('voltar');
  });

  it('plataforma barrada pelo Aggilizador: não diz que parou, e o suporte já está com o caso', async () => {
    const wrapper = await montar({
      conexao: { status: 'offline', failure: { cause: 'access_blocked' } },
    });

    expect(titulo(wrapper)).toBe(`${P}.FRASE.BLOQUEADO`);
    expect(selo(wrapper).text()).toBe(`${P}.SELO.COM_O_SUPORTE`);
    expect(destaque(wrapper).text()).toContain(`${P}.CONEXAO.BLOQUEADO.TEXTO`);
  });

  it('em pausa e com a plataforma barrada pelo Aggilizador: o aviso diz que depende do Aggilizador', async () => {
    const wrapper = await montar({
      agente: pausada,
      conexao: { status: 'offline', failure: { cause: 'access_blocked' } },
    });

    const aviso = wrapper.get('[data-aviso="conexao-bloqueado"]');
    expect(aviso.text()).toContain(`${P}.ALEM.BLOQUEADO_PAUSA`);
  });

  it('com a Cotação suspensa, a plataforma barrada não vira aviso: o topo já diz que não cota e com quem falar', async () => {
    const { marcarBloqueada } = usePlanoDaCotacao();
    marcarBloqueada(true);
    try {
      const wrapper = await montar({
        conexao: { status: 'offline', failure: { cause: 'access_blocked' } },
      });
      expect(wrapper.find('[data-aviso="conexao-bloqueado"]').exists()).toBe(
        false
      );
      expect(wrapper.find('[data-aviso="enquanto"]').exists()).toBe(false);
    } finally {
      marcarBloqueada(false);
    }
  });

  it('em pausa e com a senha recusada: a pausa no topo, a conexão como aviso (sem o "continua conversando")', async () => {
    const wrapper = await montar({
      agente: pausada,
      conexao: {
        status: 'auth_required',
        failure: { cause: 'credential_rejected' },
      },
    });

    expect(titulo(wrapper)).toBe(`${P}.FRASE.PAUSA`);
    const aviso = wrapper.get('[data-aviso="conexao-senha"]');
    expect(aviso.text()).toContain(`${P}.ALEM.SENHA_PAUSA`);
    expect(wrapper.find('[data-aviso="enquanto"]').exists()).toBe(false);
    const botao = aviso.get('[data-aviso-botao]');
    expect(botao.text()).toBe(`${P}.CONEXAO.SENHA.BOTAO`);
    await botao.trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_insurance_connections',
      query: { aba: 'conexao', acao: 'senha' },
    });
  });

  // O OK cheio da faixa no último dia fica provado em planoDoContratado.spec.js (FaixaDoPlano).
  it('#3807: no último dia grátis com a senha recusada, o botão da senha no topo fica em contorno para quem pode dar o OK', async () => {
    const { plano } = usePlanoDaCotacao();
    const senhaRecusada = {
      conexao: {
        status: 'auth_required',
        failure: { cause: 'credential_rejected' },
      },
    };
    plano.value = {
      situacao: 'gratis',
      dias_restantes: 0,
      senha_recusada: true,
      pode_mudar: true,
    };
    const ultimo = await montar(senhaRecusada);
    const botao = ultimo.get('[data-destaque-botao]');
    expect(botao.text()).toBe(`${P}.CONEXAO.SENHA.BOTAO`);
    expect(botao.classes()).toContain('ring-n-blue-9');
    expect(botao.classes()).not.toContain('bg-n-blue-11');

    // Nos outros dias grátis, a senha continua sendo o botão cheio.
    plano.value = { ...plano.value, dias_restantes: 3 };
    await flushPromises();
    expect(ultimo.get('[data-destaque-botao]').classes()).toContain(
      'bg-n-blue-11'
    );

    // Quem não pode dar o OK não perde o botão cheio da senha.
    plano.value = { ...plano.value, dias_restantes: 0, pode_mudar: false };
    await flushPromises();
    expect(ultimo.get('[data-destaque-botao]').classes()).toContain(
      'bg-n-blue-11'
    );
    plano.value = null;
  });

  it('#3807: pausada pelo plano com a senha recusada, quem administra tem a senha no cartão do topo: o aviso amarelo sai', async () => {
    const { plano } = usePlanoDaCotacao();
    plano.value = {
      situacao: 'pausado',
      senha_recusada: true,
      pode_mudar: true,
    };
    const wrapper = await montar({
      agente: pausada,
      conexao: {
        status: 'auth_required',
        failure: { cause: 'credential_rejected' },
      },
    });
    expect(wrapper.find('[data-aviso="conexao-senha"]').exists()).toBe(false);

    // Quem não administra não tem o passo no cartão: o aviso continua, com o caminho até a Conexão.
    plano.value = { ...plano.value, pode_mudar: false };
    await flushPromises();
    expect(wrapper.find('[data-aviso="conexao-senha"]').exists()).toBe(true);
    plano.value = null;
  });

  it('em pausa, sem a permissão de agentes: não oferece voltar; o recado pede, se não foi de propósito', async () => {
    permissoes.autonomia_manage = false;
    const wrapper = await montar({ agente: pausada });
    expect(wrapper.find('[data-destaque-botao]').exists()).toBe(false);
    expect(wrapper.get('[data-recado]').text()).toContain(`${P}.PAUSA.PEDIDO`);
    expect(destaque(wrapper).text()).not.toContain(`${P}.PAUSA.DE_PROPOSITO`);
  });

  it('senha recusada, atendendo: "parou de cotar", selo vermelho, o passo leva à Conexão; o que ele faz enquanto isso', async () => {
    const wrapper = await montar({
      conexao: {
        status: 'auth_required',
        failure: { cause: 'credential_rejected' },
      },
    });

    expect(titulo(wrapper)).toBe(`${P}.FRASE.PAROU`);
    expect(selo(wrapper).attributes('data-tom')).toBe('mal');
    expect(wrapper.find('[data-aviso="enquanto"]').exists()).toBe(true);
    // A lista fica, apagada, e "volta a valer" (como na aba Conexão).
    expect(wrapper.get('[data-o-que-cota]').text()).toContain(
      `${P}.COTA.PARADA`
    );
    expect(wrapper.find('[data-outros-produtos]').exists()).toBe(false);
    await destaque(wrapper).get('[data-destaque-botao]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_insurance_connections',
      query: { aba: 'conexao', acao: 'senha' },
    });
  });

  it('senha recusada, sem a permissão da Cotação: o recado pede a senha nova', async () => {
    permissoes.insurance_manage = false;
    const wrapper = await montar({
      conexao: {
        status: 'auth_required',
        failure: { cause: 'credential_rejected' },
      },
    });
    expect(wrapper.find('[data-destaque-botao]').exists()).toBe(false);
    expect(wrapper.get('[data-recado-texto]').text()).toBe(
      `${P}.CONEXAO.SENHA.RECADO`
    );
    // Sem a ordem que a pessoa não pode cumprir, e os nomes só no recado do topo.
    expect(destaque(wrapper).text()).toContain(
      `${P}.CONEXAO.SENHA.TEXTO_SO_VE`
    );
    expect(destaque(wrapper).text()).not.toContain(`${P}.CONEXAO.SENHA.NOTA`);
    expect(wrapper.get('[data-como-atende]').text()).toBe(
      `${P}.RECADO.PARA_MUDAR_GERAL`
    );
  });

  it('Aggilizador fora: o sistema está resolvendo; o suporte fica como saída secundária', async () => {
    const wrapper = await montar({
      conexao: {
        status: 'offline',
        last_healthcheck_at: '2026-12-11T12:00:00Z',
      },
    });
    expect(selo(wrapper).text()).toBe(`${P}.SELO.ESPERANDO`);
    // "Está demorando?" vem antes do botão do suporte; a nota fica só com a última verificação.
    expect(wrapper.get('[data-destaque-antes-do-botao]').text()).toBe(
      `${P}.CONEXAO.FORA.DEMORANDO`
    );
    expect(wrapper.get('[data-destaque-nota]').text()).toContain(
      `${P}.CONEXAO.ULTIMA`
    );
    await destaque(wrapper).get('[data-destaque-botao]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'central_de_ajuda',
      params: { accountId: '7' },
    });
  });

  it('sem o Aggilizador: "O que vai cotar" diz que é depois de conectar', async () => {
    const wrapper = await montar({ conexao: { status: 'not_configured' } });
    expect(titulo(wrapper)).toBe(`${P}.FRASE.SEM_CONEXAO`);
    expect(wrapper.get('[data-o-que-cota]').text()).toContain(
      `${P}.COTA.DEPOIS_DE_CONECTAR`
    );
  });

  it('conexão não lida: "Conferir de novo" relê; não deu de novo, oferece o suporte', async () => {
    const wrapper = await montar({ conexao: new Error('rede') });
    expect(titulo(wrapper)).toBe(`${P}.FRASE.NAO_LIDA`);
    expect(wrapper.find('[data-aviso="enquanto"]').exists()).toBe(false);
    const antes = api.getConnection.mock.calls.length;

    await destaque(wrapper).get('[data-destaque-botao]').trigger('click');
    await flushPromises();
    expect(api.getConnection.mock.calls.length).toBe(antes + 1);
    expect(wrapper.find('[data-destaque-de-novo]').exists()).toBe(true);

    api.getConnection.mockResolvedValue({
      data: { payload: { status: 'ready' } },
    });
    await destaque(wrapper).get('[data-destaque-botao]').trigger('click');
    await flushPromises();
    expect(selo(wrapper).attributes('data-tom')).toBe('ok');
  });

  it('sem produto: o conserto é nosso, com "Pedir ajuda ao suporte"', async () => {
    const wrapper = await montar({ agente: { ...lia, specialists: [] } });
    expect(titulo(wrapper)).toBe(`${P}.FRASE.SEM_PRODUTO`);
    expect(wrapper.find('[data-o-que-cota]').exists()).toBe(false);
    // O que ele faz com o cliente que pede cotação enquanto isso.
    expect(wrapper.get('[data-aviso="enquanto"]').text()).toContain(
      `${P}.ENQUANTO.TEXTO_SEM_PRODUTO`
    );
    await destaque(wrapper).get('[data-destaque-botao]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'central_de_ajuda',
      params: { accountId: '7' },
    });
  });

  it('em pausa e sem produto: a pausa no topo, o produto como aviso com o suporte', async () => {
    const wrapper = await montar({ agente: { ...pausada, specialists: [] } });
    expect(titulo(wrapper)).toBe(`${P}.FRASE.PAUSA`);
    expect(wrapper.find('[data-aviso="sem-produto"]').exists()).toBe(true);
  });

  it('quem só vê "Como atende" lê a quem pedir, pelo nome', async () => {
    permissoes.insurance_manage = false;
    pessoas.lista = [{ role: 'administrator', name: 'Ana Souza' }];
    const wrapper = await montar();
    expect(wrapper.get('[data-como-atende]').text()).toBe(
      `${P}.RECADO.PARA_MUDAR`
    );
  });
});
