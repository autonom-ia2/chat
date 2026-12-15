import { describe, it, expect, vi, beforeEach } from 'vitest';
import { flushPromises, mount } from '@vue/test-utils';
import PlanoDaProspeccao from './PlanoDaProspeccao.vue';
import {
  recusadaPelaPausa,
  usePlanoDaProspeccao,
} from './usePlanoDaProspeccao';

// #3912 PR 3 — a faixa do plano da Prospecção e a busca recusada pela pausa, que leva ao OK.
const api = vi.hoisted(() => ({ plano: vi.fn() }));
vi.mock('dashboard/api/autonomiaProspecting', () => ({ default: api }));
const alerta = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', () => ({ useAlert: alerta }));
const papel = vi.hoisted(() => ({ atual: 'administrator' }));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return { useMapGetter: () => computed(() => papel.atual) };
});

const abrir = vi.fn();
const montar = () =>
  mount(PlanoDaProspeccao, {
    attachTo: document.body,
    global: {
      stubs: {
        PlanoNaPagina: {
          props: ['plano', 'nome', 'fonte', 'proprio'],
          methods: { abrir },
          template:
            '<div data-plano-na-pagina :data-situacao="plano.situacao" :data-nome="nome" :data-proprio="proprio" />',
        },
      },
    },
  });

const PAUSA = {
  response: {
    status: 402,
    data: {
      error: 'As buscas novas estão em pausa.',
      code: 'prospecting.buscas_pausadas',
    },
  },
};

describe('PlanoDaProspeccao', () => {
  beforeEach(() => {
    api.plano.mockReset();
    alerta.mockReset();
    abrir.mockReset();
    papel.atual = 'administrator';
    usePlanoDaProspeccao().plano.value = null;
  });

  it('sem plano (a Prospecção liberada pela marca), nada aparece', async () => {
    api.plano.mockResolvedValue({ data: { payload: null } });
    const wrapper = montar();
    await flushPromises();
    expect(wrapper.find('[data-plano-da-prospeccao]').exists()).toBe(false);
  });

  it('com o plano, a faixa dos contratados com o nome e os textos da Prospecção', async () => {
    api.plano.mockResolvedValue({ data: { payload: { situacao: 'gratis' } } });
    const wrapper = montar();
    await flushPromises();
    const faixa = wrapper.get('[data-plano-na-pagina]');
    expect(faixa.attributes()).toMatchObject({
      'data-situacao': 'gratis',
      'data-nome': 'PROSPECCAO_PLANO.NOME',
      'data-proprio': 'PROSPECCAO',
    });
  });

  it('a leitura que falha deixa a página como estava, sem faixa', async () => {
    api.plano.mockRejectedValue(new Error('rede'));
    const wrapper = montar();
    await flushPromises();
    expect(wrapper.find('[data-plano-da-prospeccao]').exists()).toBe(false);
  });

  it('a busca recusada pela pausa: a frase do servidor, o plano relido e o OK aberto para quem administra', async () => {
    api.plano.mockResolvedValue({ data: { payload: { situacao: 'gratis' } } });
    const wrapper = montar();
    await flushPromises();
    api.plano.mockResolvedValue({ data: { payload: { situacao: 'pausado' } } });

    expect(await recusadaPelaPausa(PAUSA)).toBe(true);
    await flushPromises();

    expect(alerta).toHaveBeenCalledWith('As buscas novas estão em pausa.');
    expect(
      wrapper.get('[data-plano-na-pagina]').attributes('data-situacao')
    ).toBe('pausado');
    expect(abrir).toHaveBeenCalledWith('aceitar');
  });

  it('quem não administra não recebe a janela: a faixa, com o recado, ganha o foco', async () => {
    papel.atual = 'agent';
    // O jsdom não rola a página.
    Element.prototype.scrollIntoView = vi.fn();
    api.plano.mockResolvedValue({ data: { payload: { situacao: 'pausado' } } });
    const wrapper = montar();
    await flushPromises();

    await recusadaPelaPausa(PAUSA);
    await flushPromises();

    expect(abrir).not.toHaveBeenCalled();
    expect(document.activeElement).toBe(
      wrapper.get('[data-plano-da-prospeccao]').element
    );
    wrapper.unmount();
  });

  it('outro erro não é a pausa: quem chamou mostra o dele', async () => {
    expect(
      await recusadaPelaPausa({ response: { status: 500, data: {} } })
    ).toBe(false);
    expect(await recusadaPelaPausa(new Error('rede'))).toBe(false);
    expect(
      await recusadaPelaPausa({
        response: { status: 402, data: { code: 'outro' } },
      })
    ).toBe(false);
    expect(alerta).not.toHaveBeenCalled();
  });
});
