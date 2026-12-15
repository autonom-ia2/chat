import { describe, it, expect, vi, beforeEach } from 'vitest';
import { flushPromises, mount } from '@vue/test-utils';
import OfertaDaProspeccao from './OfertaDaProspeccao.vue';

// #3912 PR 2 — a oferta da Prospecção: o preço vem do servidor, "Quero testar grátis" grava o plano, relê a conta e
// leva ao começo da Prospecção, e nenhum caminho triste deixa a pessoa sem saber o que fazer.
const api = vi.hoisted(() => ({ oferta: vi.fn(), comecarOferta: vi.fn() }));
vi.mock('dashboard/api/autonomiaProspecting', () => ({ default: api }));
const dispatch = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
}));
const replace = vi.hoisted(() => vi.fn());
const alerta = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', () => ({ useAlert: alerta }));
vi.mock('vue-router', () => ({ useRouter: () => ({ replace }) }));

const conta = vi.hoisted(() => ({ atual: null, nova: false }));
vi.mock('dashboard/composables/useAccount', async () => {
  const { computed } = await import('vue');
  return {
    useAccount: () => ({
      accountId: computed(() => 9),
      currentAccount: computed(() => conta.atual),
      isCloudFeatureEnabled: flag => flag === 'prospeccao_nova' && conta.nova,
    }),
  };
});
const SO_A_OFERTA = { autonomia_prospecting_oferta: true };
const ABERTA = { autonomia_prospecting_enabled: true };

const PRECO = { dias_gratis: 7, preco_mensal_centavos: 4700, moeda: 'BRL' };

const montar = () =>
  mount(OfertaDaProspeccao, {
    global: {
      stubs: {
        FaleComAGente: {
          props: ['motivo'],
          template: '<span data-fale :data-motivo="motivo" />',
        },
        AgenteBotao: {
          props: ['carregando'],
          emits: ['click'],
          template:
            '<button :data-carregando="carregando" @click="$emit(`click`)"><slot /></button>',
        },
        CanaisHeroi: {
          props: ['rotulo', 'frase'],
          template:
            '<section><h1>{{ frase }}</h1><slot name="apoio" /><slot name="destaque" /></section>',
        },
      },
    },
  });

const comecarComPreco = async () => {
  api.oferta.mockResolvedValue({ data: { payload: PRECO } });
  api.comecarOferta.mockResolvedValue({ data: { payload: { pagina: true } } });
  const wrapper = montar();
  await flushPromises();
  await wrapper.get('[data-oferta-comecar]').trigger('click');
  await flushPromises();
  return wrapper;
};

describe('OfertaDaProspeccao', () => {
  beforeEach(() => {
    api.oferta.mockReset();
    api.comecarOferta.mockReset();
    dispatch.mockReset();
    replace.mockReset();
    alerta.mockReset();
    conta.atual = SO_A_OFERTA;
    conta.nova = false;
    dispatch.mockImplementation(async () => {
      conta.atual = ABERTA;
    });
  });

  it('mostra o preço do servidor e, ao começar, grava o plano, relê a conta e abre a Prospecção', async () => {
    api.oferta.mockResolvedValue({ data: { payload: PRECO } });
    const wrapper = montar();
    await flushPromises();
    expect(wrapper.get('[data-oferta-preco]').text()).toContain(
      'PROSPECCAO_OFERTA.LINHA_PRECO'
    );

    api.comecarOferta.mockResolvedValue({
      data: { payload: { pagina: true } },
    });
    await wrapper.get('[data-oferta-comecar]').trigger('click');
    await flushPromises();

    expect(api.comecarOferta).toHaveBeenCalledTimes(1);
    expect(api.comecarOferta).toHaveBeenCalledWith({
      dias_gratis: 7,
      preco_mensal_centavos: 4700,
    });
    expect(dispatch).toHaveBeenCalledWith('accounts/get');
    expect(replace).toHaveBeenCalledWith({
      name: 'autonomia_prospecting_search',
      params: { accountId: 9 },
    });
  });

  it('com as telas novas, começar abre "Achar empresas"', async () => {
    conta.nova = true;
    await comecarComPreco();

    expect(replace).toHaveBeenCalledWith({
      name: 'autonomia_prospecting_achar',
      params: { accountId: 9 },
    });
  });

  it('o plano gravou, mas a conta relida ainda não abre: um botão abre a Prospecção, no lugar do começar', async () => {
    dispatch.mockResolvedValue(undefined);
    const wrapper = await comecarComPreco();

    expect(replace).not.toHaveBeenCalled();
    expect(wrapper.get('[data-oferta-recarregar-texto]').text()).toBe(
      'PROSPECCAO_OFERTA.PRONTO'
    );
    expect(wrapper.get('[data-oferta-recarregar]').text()).toBe(
      'PROSPECCAO_OFERTA.ABRIR'
    );
    expect(wrapper.find('[data-oferta-comecar]').exists()).toBe(false);
  });

  it('o preço não veio: sem número nem botão de começar, com "Tentar de novo"', async () => {
    api.oferta
      .mockRejectedValueOnce(new Error('rede'))
      .mockResolvedValue({ data: { payload: PRECO } });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.find('[data-oferta-comecar]').exists()).toBe(false);
    await wrapper.get('[data-oferta-tentar]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-oferta-comecar]').exists()).toBe(true);
  });

  it('o preço não veio duas vezes: a frase muda e "Fale com a gente" aparece junto do "Tentar de novo"', async () => {
    api.oferta.mockRejectedValue(new Error('rede'));
    const wrapper = montar();
    await flushPromises();
    expect(wrapper.find('[data-oferta-ajuda]').exists()).toBe(false);

    await wrapper.get('[data-oferta-tentar]').trigger('click');
    await flushPromises();
    expect(wrapper.text()).toContain('PROSPECCAO_OFERTA.NAO_LEU_DE_NOVO');
    expect(wrapper.get('[data-oferta-ajuda]').attributes('data-motivo')).toBe(
      'prospeccao'
    );
    expect(wrapper.find('[data-oferta-tentar]').exists()).toBe(true);
  });

  it('depois de começar, o cartão do preço diz que os dias já começaram', async () => {
    dispatch.mockResolvedValue(undefined);
    const wrapper = await comecarComPreco();

    expect(wrapper.text()).toContain('PROSPECCAO_OFERTA.PRECO.GRATIS_COMECOU');
    expect(wrapper.text()).not.toContain(
      'PROSPECCAO_OFERTA.PRECO.GRATIS_TEXTO'
    );
  });

  it('o preço mudou com a página aberta: um aviso neutro com o número novo, sem contar como falha', async () => {
    api.oferta.mockResolvedValue({ data: { payload: PRECO } });
    api.comecarOferta.mockRejectedValueOnce({
      response: {
        status: 409,
        data: {
          error: 'oferta_mudou',
          message: 'O preço mudou.',
          payload: { ...PRECO, preco_mensal_centavos: 5900 },
        },
      },
    });
    const wrapper = montar();
    await flushPromises();
    await wrapper.get('[data-oferta-comecar]').trigger('click');
    await flushPromises();

    expect(wrapper.get('[data-oferta-mudou]').text()).toBe(
      'PROSPECCAO_OFERTA.OFERTA_MUDOU'
    );
    expect(wrapper.find('[data-oferta-erro]').exists()).toBe(false);
    expect(wrapper.find('[data-oferta-ajuda]').exists()).toBe(false);
    expect(dispatch).not.toHaveBeenCalled();
  });

  it('sem resposta do servidor ao começar: relê a conta e, se o teste começou, abre a Prospecção', async () => {
    api.oferta.mockResolvedValue({ data: { payload: PRECO } });
    api.comecarOferta.mockRejectedValueOnce(new Error('rede'));
    const wrapper = montar();
    await flushPromises();
    await wrapper.get('[data-oferta-comecar]').trigger('click');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('accounts/get');
    expect(replace).toHaveBeenCalledWith({
      name: 'autonomia_prospecting_search',
      params: { accountId: 9 },
    });
    expect(wrapper.find('[data-oferta-erro]').exists()).toBe(false);
  });

  it('sem resposta e a conta sem o teste: não diz que nada mudou, pede outro toque', async () => {
    dispatch.mockResolvedValue(undefined);
    api.oferta.mockResolvedValue({ data: { payload: PRECO } });
    api.comecarOferta.mockRejectedValueOnce(new Error('rede'));
    const wrapper = montar();
    await flushPromises();
    await wrapper.get('[data-oferta-comecar]').trigger('click');
    await flushPromises();

    expect(replace).not.toHaveBeenCalled();
    expect(wrapper.get('[data-oferta-erro]').text()).toBe(
      'PROSPECCAO_OFERTA.ERRO_SEM_RESPOSTA'
    );
  });

  it('a oferta sumiu (404, o teste começou em outra aba): relê a conta e abre a Prospecção', async () => {
    api.oferta.mockRejectedValue({ response: { status: 404 } });
    montar();
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('accounts/get');
    expect(replace).toHaveBeenCalledWith({
      name: 'autonomia_prospecting_search',
      params: { accountId: 9 },
    });
  });

  it('a oferta foi desligada com a página aberta (404, sem o teste): avisa e volta ao início', async () => {
    dispatch.mockResolvedValue(undefined);
    api.oferta.mockRejectedValue({ response: { status: 404 } });
    montar();
    await flushPromises();

    expect(alerta).toHaveBeenCalledWith('PROSPECCAO_OFERTA.SAIU');
    expect(replace).toHaveBeenCalledWith({
      name: 'home',
      params: { accountId: 9 },
    });
  });

  it('a resposta que chega depois de sair da página não leva a pessoa de volta', async () => {
    api.oferta.mockResolvedValue({ data: { payload: PRECO } });
    let responder;
    api.comecarOferta.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const wrapper = montar();
    await flushPromises();
    await wrapper.get('[data-oferta-comecar]').trigger('click');
    wrapper.unmount();
    responder({ data: { payload: { pagina: true } } });
    await flushPromises();

    expect(replace).not.toHaveBeenCalled();
  });

  it('com o preço em zero, a oferta não fala em pagar', async () => {
    api.oferta.mockResolvedValue({
      data: { payload: { ...PRECO, preco_mensal_centavos: 0 } },
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.get('[data-oferta-preco]').text()).toBe(
      'PROSPECCAO_OFERTA.LINHA_PRECO_ZERO'
    );
    expect(wrapper.text()).toContain('PROSPECCAO_OFERTA.PRECO.DEPOIS_ZERO');
    expect(wrapper.text()).not.toContain(
      'PROSPECCAO_OFERTA.PRECO.GRATIS_TITULO'
    );
    expect(wrapper.text()).not.toContain(
      'PROSPECCAO_OFERTA.PRECO.DEPOIS_TEXTO'
    );
  });

  it('o começo falhou: a mensagem do servidor (ou a nossa), o botão continua e, na segunda, "Fale com a gente"', async () => {
    api.oferta.mockResolvedValue({ data: { payload: PRECO } });
    api.comecarOferta.mockRejectedValueOnce({
      response: {
        status: 403,
        data: {
          error: 'somente_administrador',
          message: 'Só quem administra.',
        },
      },
    });
    const wrapper = montar();
    await flushPromises();
    await wrapper.get('[data-oferta-comecar]').trigger('click');
    await flushPromises();

    expect(wrapper.get('[data-oferta-erro]').text()).toBe(
      'Só quem administra.'
    );
    expect(dispatch).not.toHaveBeenCalled();
    expect(wrapper.find('[data-oferta-ajuda]').exists()).toBe(false);

    api.comecarOferta.mockRejectedValueOnce({
      response: { status: 500, data: {} },
    });
    await wrapper.get('[data-oferta-comecar]').trigger('click');
    await flushPromises();
    expect(wrapper.get('[data-oferta-erro]').text()).toBe(
      'PROSPECCAO_OFERTA.ERRO_DE_NOVO'
    );
    expect(wrapper.get('[data-oferta-ajuda]').attributes('data-motivo')).toBe(
      'prospeccao'
    );
  });
});
