/* eslint-disable vue/one-component-per-file -- a página e os stubs do teste vivem aqui */
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { defineComponent, h, onMounted } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import TopoDoAgente from './TopoDoAgente.vue';
import CorpoDoAgente from './CorpoDoAgente.vue';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';
import { usePlanoDaCotacao } from '../plano/usePlanoDaCotacao';

// #3704 PR 2 — a conta sem o Agente de Cotação: o topo convida a criar, o corpo mostra o que ele faz e os três
// passos, e a gaveta cria com um caminho para cada resposta do servidor (decisão 2).
const api = vi.hoisted(() => ({
  getQuoteAgent: vi.fn(),
  getMeasurement: vi.fn(),
  getConnection: vi.fn(),
  createQuoteAgent: vi.fn(),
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
const useAlert = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', () => ({ useAlert }));
const getters = vi.hoisted(() => ({
  'globalConfig/get': { whatsappConnectionHelpEmail: 'ajuda@exemplo.test' },
  getCurrentUser: { name: 'John' },
  'accounts/getAccount': () => ({ name: 'Conta Exemplo' }),
  'agents/getAgents': [
    { role: 'administrator', name: 'Ana Souza' },
    { role: 'agent', name: 'Bruna Lima' },
  ],
}));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return {
    useMapGetter: nome => computed(() => getters[nome]),
    useStore: () => ({ dispatch: vi.fn() }),
  };
});
const abrirEmail = vi.hoisted(() => vi.fn());
vi.mock(
  'dashboard/routes/dashboard/settings/inbox/canais/adicionar/abrirEmail',
  () => ({ abrirEmail })
);
const copiar = vi.hoisted(() => vi.fn());
vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: copiar }));

const push = vi.hoisted(() => vi.fn());
vi.mock('vue-router', () => ({
  useRouter: () => ({
    push,
    resolve: ({ name }) => ({ href: `/app/accounts/7/${name}` }),
  }),
  useRoute: () => ({ params: { accountId: '7' } }),
}));

const criada = {
  id: 9,
  name: 'Lia',
  agent_type: 'insurance_quote',
  enabled: true,
  status: 'active',
  tem_onde_trabalhar: false,
  specialists: [{ slug: 'cotacao_auto', name: 'Automóvel' }],
  cotacao: { nome_corretora: 'Corretora Exemplo', comportamento: 'consultivo' },
};
const CAMPOS = { nomeAgente: 'Lia', nomeCorretora: 'Corretora Exemplo' };

const Pagina = defineComponent({
  setup: () => {
    const { carregar } = useAgenteDaCotacao();
    onMounted(carregar);
    return () => h('div', [h(TopoDoAgente), h(CorpoDoAgente)]);
  },
});

// A gaveta e o formulário de verdade têm teleporte, foco e validação próprios (com specs deles); aqui basta o
// formulário mandar os campos e mostrar a recusa que recebe.
const Gaveta = defineComponent({
  props: { podeFechar: { type: Function, default: null } },
  emits: ['fechar'],
  setup:
    (props, { slots, emit }) =>
    () =>
      h('div', { 'data-gaveta': '' }, [
        h('button', {
          'data-x': '',
          onClick: () => {
            if (!props.podeFechar || props.podeFechar()) emit('fechar');
          },
        }),
        slots.default?.(),
        h('footer', slots.rodape?.()),
      ]),
});
const Formulario = defineComponent({
  props: { erro: { type: Object, default: null } },
  emits: ['enviar'],
  setup(props, { emit, expose }) {
    expose({
      enviar: () => emit('enviar', CAMPOS),
      temMudanca: () => true,
    });
    return () =>
      h('div', { 'data-formulario': '', 'data-campo': props.erro?.campo }, [
        h('input', { 'data-primeiro-campo': '' }),
        props.erro?.texto,
      ]);
  },
});
const AbaAntiga = defineComponent({ template: '<div data-aba-antiga />' });

const montar = async () => {
  const wrapper = mount(Pagina, {
    attachTo: document.body,
    global: {
      stubs: {
        RouterLink: { props: ['to'], template: '<a data-link><slot /></a>' },
        AgenteGaveta: Gaveta,
        DadosDaCorretoraForm: Formulario,
        InsuranceAgentTab: AbaAntiga,
        CotacaoNaPagina: { template: '<section data-como-atende />' },
        GavetaDaCotacao: { template: '<div />' },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const abrirECriar = async wrapper => {
  await wrapper.get('[data-criar-agente]').trigger('click');
  await flushPromises();
  await wrapper.get('[data-criar-enviar]').trigger('click');
  await flushPromises();
};

describe('Agente de Cotação: sem agente', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    usePlanoDaCotacao().plano.value = null;
    permissoes.insurance_manage = true;
    permissoes.autonomia_manage = true;
    getters['globalConfig/get'] = {
      whatsappConnectionHelpEmail: 'ajuda@exemplo.test',
    };
    api.getQuoteAgent.mockResolvedValue({ data: { payload: null } });
    api.getMeasurement.mockResolvedValue({ data: { payload: { quotes: 0 } } });
    api.getConnection.mockResolvedValue({
      data: { payload: { status: 'ready' } },
    });
  });

  it('o topo convida a criar, sem selo, e o corpo mostra o que ele faz e os três passos', async () => {
    const wrapper = await montar();

    expect(wrapper.get('[data-titulo-da-tela]').text()).toBe(
      'INSURANCE.AGENTE_CRIAR.TOPO.FRASE'
    );
    expect(wrapper.find('[data-topo-selo]').exists()).toBe(false);
    expect(wrapper.find('[data-criar-agente]').exists()).toBe(true);
    expect(wrapper.findAll('[data-o-que-faz] li')).toHaveLength(4);
    const passos = wrapper.findAll('[data-passo]');
    expect(passos.map(p => p.attributes('data-estado'))).toEqual([
      'feito',
      'agora',
      'falta',
    ]);
    expect(wrapper.find('[data-ir-para-conexao]').exists()).toBe(false);
    expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
    expect(wrapper.find('[data-gaveta]').exists()).toBe(false);
    expect(wrapper.get('[data-aviso-da-criacao]').isVisible()).toBe(false);
    wrapper.unmount();
  });

  it('sem a conexão, o primeiro passo leva à aba Conexão', async () => {
    api.getConnection.mockResolvedValue({
      data: { payload: { status: 'not_configured' } },
    });
    const wrapper = await montar();

    // O passo de agora (criar, o mesmo do topo) vem primeiro; conectar fica para depois.
    expect(
      wrapper.findAll('[data-passo]').map(p => p.attributes('data-passo'))
    ).toEqual(['criar', 'conexao', 'canal']);
    expect(
      wrapper.get('[data-passo="conexao"]').attributes('data-estado')
    ).toBe('falta');
    const botao = wrapper.get('[data-ir-para-conexao]');
    expect(botao.text()).toBe('INSURANCE.AGENTE_CRIAR.PASSOS.CONECTAR');
    await botao.trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_insurance_connections',
      query: { aba: 'conexao' },
    });
    wrapper.unmount();
  });

  it('#3719: com os dias grátis guardados e sem conectar, o passo é conectar; criar continua possível', async () => {
    api.getConnection.mockResolvedValue({
      data: { payload: { status: 'not_configured' } },
    });
    usePlanoDaCotacao().plano.value = { agente_criado: false };
    const wrapper = await montar();

    expect(
      wrapper
        .findAll('[data-passo]')
        .map(p => [p.attributes('data-passo'), p.attributes('data-estado')])
    ).toEqual([
      ['conexao', 'agora'],
      ['criar', 'falta'],
      ['canal', 'falta'],
    ]);
    const topo = wrapper.get('[data-conectar-primeiro]');
    expect(topo.findAll('button').map(b => b.text())).toEqual([
      'INSURANCE.AGENTE_CRIAR.DESTAQUE.CONECTAR',
      'INSURANCE.AGENTE_CRIAR.DESTAQUE.CRIAR_AGORA',
    ]);
    await topo.get('button').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_insurance_connections',
      query: { aba: 'conexao' },
    });
    wrapper.unmount();
  });

  it('#3719: com os dias guardados e já conectado, o passo é criar', async () => {
    usePlanoDaCotacao().plano.value = { agente_criado: false };
    const wrapper = await montar();
    expect(wrapper.find('[data-conectar-primeiro]').exists()).toBe(false);
    expect(wrapper.find('[data-criar-agente]').exists()).toBe(true);
    wrapper.unmount();
  });

  it('criou (201): a aba passa ao agente, sem sair da Cotação', async () => {
    api.createQuoteAgent.mockResolvedValue({ data: { payload: criada } });
    const wrapper = await montar();
    await abrirECriar(wrapper);

    expect(api.createQuoteAgent).toHaveBeenCalledWith(CAMPOS);
    expect(wrapper.find('[data-gaveta]').exists()).toBe(false);
    expect(wrapper.find('[data-corpo-sem-agente]').exists()).toBe(false);
    // O "pronto" vai no cartão do topo, junto do passo que falta, e o foco vai para o botão desse passo, descrito pelo
    // "pronto" e pelo título (o aviso verde à parte repetiria o que falta).
    expect(wrapper.get('[data-aviso-da-criacao]').isVisible()).toBe(false);
    expect(wrapper.get('[data-destaque-criado]').text()).toBe(
      'INSURANCE.AGENTE_CRIAR.CRIADO.NO_TOPO'
    );
    const botao = wrapper.get('[data-destaque-botao]');
    expect(document.activeElement).toBe(botao.element);
    expect(botao.attributes('aria-describedby')).toBe(
      'destaque-criado destaque-titulo'
    );
    // A página do agente depende do módulo Agentes na conta; sem ele, o painel mandaria para o início.
    expect(push).not.toHaveBeenCalled();
    // O próximo passo é o do topo da aba (#3704 PR 3): escolher onde atende, sem a aba antiga.
    expect(wrapper.find('[data-aba-antiga]').exists()).toBe(false);
    expect(wrapper.find('[data-destaque="sem-canal"]').exists()).toBe(true);
    wrapper.unmount();
  });

  it('criou sem a permissão de agentes: fica na aba e diz a quem pedir o canal', async () => {
    permissoes.autonomia_manage = false;
    api.createQuoteAgent.mockResolvedValue({ data: { payload: criada } });
    const wrapper = await montar();
    await abrirECriar(wrapper);

    // O topo traz o recado para quem administra; o foco vai para "Copiar o recado".
    expect(wrapper.get('[data-aviso-da-criacao]').isVisible()).toBe(false);
    expect(wrapper.find('[data-destaque-criado]').exists()).toBe(true);
    expect(document.activeElement).toBe(
      wrapper.get('[data-copiar-recado]').element
    );
    expect(push).not.toHaveBeenCalled();
    wrapper.unmount();
  });

  it('recusa de um campo (422): o formulário recebe o campo, e a gaveta continua aberta', async () => {
    api.createQuoteAgent.mockRejectedValue({
      response: {
        status: 422,
        data: { code: 'obrigatorio', campo: 'nome_corretora', error: 'x' },
      },
    });
    const wrapper = await montar();
    await abrirECriar(wrapper);

    expect(wrapper.get('[data-formulario]').attributes('data-campo')).toBe(
      'nome_corretora'
    );
    expect(wrapper.find('[data-criar-falhou]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('sem resposta (rede): pede para criar de novo; na segunda vez, oferece o suporte', async () => {
    api.createQuoteAgent.mockRejectedValue(new Error('Network Error'));
    const wrapper = await montar();
    await abrirECriar(wrapper);

    const aviso = wrapper.get('[data-criar-falhou]');
    expect(aviso.attributes('data-criar-falhou')).toBe('rede');
    expect(aviso.attributes('role')).toBe('alert');
    expect(wrapper.find('[data-rede-de-novo]').exists()).toBe(false);
    expect(wrapper.find('[data-gaveta]').exists()).toBe(true);

    await wrapper.get('[data-criar-enviar]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-rede-de-novo]').exists()).toBe(true);
    await wrapper.get('[data-pedir-ajuda]').trigger('click');
    // O pedido vai por e-mail para a equipe, e a gaveta fica aberta com o que foi escrito.
    expect(abrirEmail).toHaveBeenCalledTimes(1);
    expect(abrirEmail.mock.calls[0][0]).toContain('mailto:ajuda@exemplo.test');
    expect(push).not.toHaveBeenCalled();
    expect(wrapper.find('[data-gaveta]').exists()).toBe(true);
    wrapper.unmount();
  });

  it('erro nosso (500): diz que nada foi criado e leva ao suporte; o botão de criar vira secundário', async () => {
    api.createQuoteAgent.mockRejectedValue({
      response: { status: 500, data: { error: 'configuracao_invalida' } },
    });
    const wrapper = await montar();
    await abrirECriar(wrapper);

    expect(
      wrapper.get('[data-criar-falhou]').attributes('data-criar-falhou')
    ).toBe('nosso');
    expect(wrapper.get('[data-criar-falhou]').text()).toContain(
      'INSURANCE.AGENTE_CRIAR.GAVETA.NOSSO.TITULO'
    );
    await wrapper.get('[data-pedir-ajuda]').trigger('click');
    expect(abrirEmail).toHaveBeenCalledTimes(1);
    wrapper.unmount();
  });

  it('sem o e-mail da equipe na instalação: a Central abre numa aba nova, com o recado pronto, e a gaveta continua', async () => {
    getters['globalConfig/get'] = {};
    const abrir = vi.spyOn(window, 'open').mockImplementation(() => null);
    api.createQuoteAgent.mockRejectedValue({
      response: { status: 500, data: { error: 'configuracao_invalida' } },
    });
    const wrapper = await montar();
    await abrirECriar(wrapper);

    expect(wrapper.get('[data-criar-falhou]').text()).toContain(
      'INSURANCE.AGENTE_CRIAR.GAVETA.NOSSO.TEXTO_CENTRAL'
    );
    expect(wrapper.find('[data-pedir-ajuda]').exists()).toBe(false);
    await wrapper.get('[data-abrir-central]').trigger('click');
    expect(abrir).toHaveBeenCalledWith(
      '/app/accounts/7/central_de_ajuda',
      '_blank',
      'noopener'
    );
    expect(push).not.toHaveBeenCalled();
    expect(wrapper.find('[data-gaveta]').exists()).toBe(true);
    // O recado para o chat de suporte da Central fica à vista: o que aconteceu, para a pessoa ter o que levar.
    // Copiar vem primeiro: a pessoa abre a Central já com o recado na mão.
    const botoes = wrapper
      .findAll('[data-recado-suporte] button')
      .map(b => Object.keys(b.attributes()).find(k => k.startsWith('data-')));
    expect(botoes).toEqual([
      'data-copiar-recado-suporte',
      'data-abrir-central',
    ]);
    const recado = wrapper.get('[data-recado-suporte-campo]').element.value;
    expect(recado).toContain('INSURANCE.AGENTE_CRIAR.GAVETA.PEDIDO.INTRO');
    expect(recado).toContain('CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA.O_QUE');
    copiar.mockResolvedValue();
    await wrapper.get('[data-copiar-recado-suporte]').trigger('click');
    await flushPromises();
    expect(copiar).toHaveBeenCalledWith(recado);
    expect(wrapper.get('[data-recado-suporte-copiado]').text()).toBe(
      'INSURANCE.AGENTE_CRIAR.GAVETA.RECADO.COPIADO'
    );
    // Continuar escrevendo leva ao primeiro campo que se escreve, não ao recado (só leitura).
    await wrapper.get('[data-x]').trigger('click');
    await flushPromises();
    await wrapper.get('[data-continuar-escrevendo]').trigger('click');
    await flushPromises();
    expect(document.activeElement).toBe(
      wrapper.get('[data-primeiro-campo]').element
    );
    abrir.mockRestore();
    wrapper.unmount();
  });

  it('com erro na tela, a pergunta de sair aparece sozinha; continuar traz o erro de volta', async () => {
    api.createQuoteAgent.mockRejectedValue({
      response: { status: 500, data: { error: 'configuracao_invalida' } },
    });
    const wrapper = await montar();
    await abrirECriar(wrapper);
    expect(wrapper.find('[data-criar-falhou]').exists()).toBe(true);

    await wrapper.get('[data-x]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-sair-sem-criar]').exists()).toBe(true);
    expect(wrapper.find('[data-criar-falhou]').exists()).toBe(false);

    await wrapper.get('[data-continuar-escrevendo]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-criar-falhou]').exists()).toBe(true);

    // Criar com a pergunta aberta: ela sai, e a nova falha aparece.
    await wrapper.get('[data-x]').trigger('click');
    await flushPromises();
    await wrapper.get('[data-criar-enviar]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-sair-sem-criar]').exists()).toBe(false);
    expect(wrapper.find('[data-criar-falhou]').exists()).toBe(true);
    wrapper.unmount();
  });

  it('fechar com algo escrito pergunta antes; continuar mantém a gaveta, sair fecha', async () => {
    const wrapper = await montar();
    await wrapper.get('[data-criar-agente]').trigger('click');
    await flushPromises();

    await wrapper.get('[data-x]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-gaveta]').exists()).toBe(true);
    expect(document.activeElement).toBe(
      wrapper.get('[data-sair-sem-criar]').element
    );
    await wrapper.get('[data-continuar-escrevendo]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-sair-sem-criar]').exists()).toBe(false);
    expect(document.activeElement).toBe(
      wrapper.get('[data-primeiro-campo]').element
    );

    await wrapper.get('[data-x]').trigger('click');
    await flushPromises();
    await wrapper.get('[data-sair]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-gaveta]').exists()).toBe(false);
    wrapper.unmount();
  });

  it.each([
    ['504 do proxy', { response: { status: 504, data: {} } }],
    ['429', { response: { status: 429, data: {} } }],
  ])(
    '%s: não dá para saber se criou, então pede para criar de novo',
    async (_caso, falha) => {
      api.createQuoteAgent.mockRejectedValue(falha);
      const wrapper = await montar();
      await abrirECriar(wrapper);

      expect(
        wrapper.get('[data-criar-falhou]').attributes('data-criar-falhou')
      ).toBe('rede');
      wrapper.unmount();
    }
  );

  it('a conexão não leu: o primeiro passo leva a ver a conexão, sem dizer que falta conectar', async () => {
    api.getConnection.mockRejectedValue(new Error('rede'));
    const wrapper = await montar();

    expect(wrapper.get('[data-ir-para-conexao]').text()).toBe(
      'INSURANCE.AGENTE_CRIAR.PASSOS.VER_CONEXAO'
    );
    wrapper.unmount();
  });

  it('já existia (409): a gaveta fecha, a aba mostra o agente que existe e avisa que o escrito não foi usado', async () => {
    api.createQuoteAgent.mockRejectedValue({
      response: { status: 409, data: { payload: criada } },
    });
    const wrapper = await montar();
    await abrirECriar(wrapper);

    expect(wrapper.find('[data-gaveta]').exists()).toBe(false);
    expect(wrapper.get('[data-ja-existia]').text()).toContain(
      'INSURANCE.AGENTE_CRIAR.JA_EXISTIA.TITULO'
    );
    expect(wrapper.get('[data-topo-apoio]').text()).toContain(
      'Corretora Exemplo'
    );
    expect(push).not.toHaveBeenCalled();
    expect(document.activeElement).toBe(
      wrapper.get('[data-ja-existia]').element
    );
    wrapper.unmount();
  });

  it('409 sem o agente na resposta: a gaveta fecha e a aba lê de novo', async () => {
    api.createQuoteAgent.mockRejectedValue({
      response: { status: 409, data: {} },
    });
    const wrapper = await montar();
    api.getQuoteAgent.mockResolvedValue({ data: { payload: criada } });
    await abrirECriar(wrapper);

    expect(wrapper.find('[data-gaveta]').exists()).toBe(false);
    expect(api.getQuoteAgent).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-corpo-sem-agente]').exists()).toBe(false);
    expect(wrapper.get('[data-ja-existia]').isVisible()).toBe(true);
    wrapper.unmount();
  });

  it('quem só vê: o topo diz que falta criar e copia o recado para quem administra', async () => {
    permissoes.insurance_manage = false;
    copiar.mockResolvedValue();
    const wrapper = await montar();

    expect(wrapper.get('[data-titulo-da-tela]').text()).toBe(
      'INSURANCE.AGENTE_CRIAR.TOPO.FRASE_SO_VE'
    );
    expect(wrapper.find('[data-criar-agente]').exists()).toBe(false);
    expect(wrapper.get('[data-quem-administra]').text()).toBe(
      'INSURANCE.AGENTE_CRIAR.SO_VE.TEXTO'
    );
    await wrapper.get('[data-copiar-recado]').trigger('click');
    await flushPromises();
    expect(copiar).toHaveBeenCalledWith('INSURANCE.AGENTE_CRIAR.SO_VE.RECADO');
    expect(wrapper.get('[data-recado-copiado]').text()).toBe(
      'INSURANCE.AGENTE_CRIAR.SO_VE.COPIADO'
    );
    wrapper.unmount();
  });

  it('quem só vê e a cópia falha: o recado vira um campo selecionado, que se copia também no celular', async () => {
    permissoes.insurance_manage = false;
    copiar.mockRejectedValue(new Error('negado'));
    const wrapper = await montar();
    await wrapper.get('[data-copiar-recado]').trigger('click');
    await flushPromises();

    expect(wrapper.get('[data-recado-copiado]').text()).toBe(
      'INSURANCE.AGENTE_CRIAR.SO_VE.NAO_COPIOU'
    );
    const campo = wrapper.get('[data-recado-campo]').element;
    expect(campo.readOnly).toBe(true);
    expect(document.activeElement).toBe(campo);
    expect(campo.value.slice(campo.selectionStart, campo.selectionEnd)).toBe(
      'INSURANCE.AGENTE_CRIAR.SO_VE.RECADO'
    );
    wrapper.unmount();
  });

  it('abriu de novo depois de uma falha e não há agente: o foco vai para o título de criar', async () => {
    api.getQuoteAgent.mockRejectedValueOnce(new Error('rede'));
    const wrapper = await montar();
    api.getQuoteAgent.mockResolvedValue({ data: { payload: null } });

    await wrapper.get('[data-abrir-de-novo]').trigger('click');
    await flushPromises();

    expect(document.activeElement?.tagName).toBe('H1');
    expect(document.activeElement.textContent).toContain(
      'INSURANCE.AGENTE_CRIAR.TOPO.FRASE'
    );
    wrapper.unmount();
  });
});
