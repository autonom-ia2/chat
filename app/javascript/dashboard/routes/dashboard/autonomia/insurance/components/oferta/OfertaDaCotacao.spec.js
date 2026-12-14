import { describe, it, expect, vi, beforeEach } from 'vitest';
import { flushPromises, mount } from '@vue/test-utils';
import OfertaDaCotacao from './OfertaDaCotacao.vue';

// #3719 PR 3c — a oferta do Agente de Cotação: o preço vem do servidor, "Quero testar grátis" grava o plano e relê a
// conta (a página troca a oferta pelas abas), e nenhum caminho triste deixa a pessoa sem saber o que fazer.
const api = vi.hoisted(() => ({ oferta: vi.fn(), comecarOferta: vi.fn() }));
vi.mock('dashboard/api/autonomiaInsurance', () => ({ default: api }));
const dispatch = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
}));

const conta = vi.hoisted(() => ({ atual: null }));
vi.mock('dashboard/composables/useAccount', async () => {
  const { computed } = await import('vue');
  return {
    useAccount: () => ({ currentAccount: computed(() => conta.atual) }),
  };
});
const SO_A_OFERTA = { autonomia_insurance_oferta: true };
const ABERTA = { autonomia_insurance_pagina: true };

const PRECO = { dias_gratis: 7, preco_mensal_centavos: 49700, moeda: 'BRL' };

const montar = () =>
  mount(OfertaDaCotacao, {
    global: {
      stubs: {
        FaleComAGente: { template: '<span data-fale />' },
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

describe('OfertaDaCotacao', () => {
  beforeEach(() => {
    api.oferta.mockReset();
    api.comecarOferta.mockReset();
    dispatch.mockReset();
    conta.atual = SO_A_OFERTA;
    dispatch.mockImplementation(async () => {
      conta.atual = ABERTA;
    });
  });

  it('mostra o preço do servidor e, ao começar, grava o plano e relê a conta', async () => {
    api.oferta.mockResolvedValue({ data: { payload: PRECO } });
    api.comecarOferta.mockResolvedValue({
      data: { payload: { pagina: true } },
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.get('[data-oferta-preco]').text()).toContain(
      'INSURANCE.OFERTA.LINHA_PRECO'
    );
    await wrapper.get('[data-oferta-comecar]').trigger('click');
    await flushPromises();

    expect(api.comecarOferta).toHaveBeenCalledTimes(1);
    expect(dispatch).toHaveBeenCalledWith('accounts/get');
    expect(wrapper.find('[data-oferta-erro]').exists()).toBe(false);
  });

  it('o plano gravou, mas a conta relida ainda não abre a página: um botão abre a Cotação, no lugar do começar', async () => {
    api.oferta.mockResolvedValue({ data: { payload: PRECO } });
    api.comecarOferta.mockResolvedValue({
      data: { payload: { pagina: true } },
    });
    dispatch.mockResolvedValue(undefined);
    const wrapper = montar();
    await flushPromises();
    await wrapper.get('[data-oferta-comecar]').trigger('click');
    await flushPromises();

    expect(wrapper.get('[data-oferta-recarregar-texto]').text()).toBe(
      'INSURANCE.OFERTA.PRONTO'
    );
    expect(wrapper.get('[data-oferta-recarregar]').text()).toBe(
      'INSURANCE.OFERTA.ABRIR'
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

  it('o começo falhou: a mensagem do servidor (ou a nossa) e o botão continua', async () => {
    api.oferta.mockResolvedValue({ data: { payload: PRECO } });
    api.comecarOferta.mockRejectedValueOnce({
      response: {
        status: 403,
        data: { message: 'Só quem administra a conta.' },
      },
    });
    const wrapper = montar();
    await flushPromises();
    await wrapper.get('[data-oferta-comecar]').trigger('click');
    await flushPromises();

    expect(wrapper.get('[data-oferta-erro]').text()).toBe(
      'Só quem administra a conta.'
    );
    expect(dispatch).not.toHaveBeenCalled();
    expect(wrapper.find('[data-oferta-ajuda]').exists()).toBe(false);

    // A segunda falha seguida aponta o "Fale com a gente", em vez da mesma frase.
    api.comecarOferta.mockRejectedValueOnce(new Error('rede'));
    await wrapper.get('[data-oferta-comecar]').trigger('click');
    await flushPromises();
    expect(wrapper.get('[data-oferta-erro]').text()).toBe(
      'INSURANCE.OFERTA.ERRO_DE_NOVO'
    );
    // e o botão fica ali, junto do aviso, não lá embaixo da página.
    expect(wrapper.find('[data-oferta-ajuda]').exists()).toBe(true);
  });
});
