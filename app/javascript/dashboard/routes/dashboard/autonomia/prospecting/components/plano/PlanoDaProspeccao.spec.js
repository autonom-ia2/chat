import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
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
let montados = [];
const montar = (props = {}) => {
  const wrapper = mount(PlanoDaProspeccao, {
    props,
    attachTo: document.body,
    global: {
      stubs: {
        PlanoNaPagina: {
          name: 'PlanoNaPagina',
          props: ['plano', 'nome', 'fonte', 'proprio'],
          emits: ['atualizado', 'fechada'],
          methods: { abrir },
          template:
            '<div data-plano-na-pagina :data-situacao="plano.situacao" :data-nome="nome" :data-proprio="proprio" />',
        },
      },
    },
  });
  montados.push(wrapper);
  return wrapper;
};

// A página que se fecha.
const sair = wrapper => {
  wrapper.unmount();
  montados = montados.filter(montado => montado !== wrapper);
};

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
    api.accountIdFromRoute = '1';
    usePlanoDaProspeccao().plano.value = null;
  });

  // O plano mora no módulo: cada teste desmonta as faixas que montou (elas contam quem ouve a recusa).
  afterEach(() => {
    montados.forEach(wrapper => wrapper.unmount());
    montados = [];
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

  it('a busca recusada pela pausa: o plano relido e o OK aberto para quem administra, dizendo que a busca não foi feita', async () => {
    api.plano.mockResolvedValue({ data: { payload: { situacao: 'gratis' } } });
    const wrapper = montar();
    await flushPromises();
    api.plano.mockResolvedValue({ data: { payload: { situacao: 'pausado' } } });

    expect(await recusadaPelaPausa(PAUSA)).toBe(true);
    await flushPromises();

    expect(
      wrapper.get('[data-plano-na-pagina]').attributes('data-situacao')
    ).toBe('pausado');
    expect(abrir).toHaveBeenCalledWith('aceitar', { porBusca: true });
    // A janela explica: sem aviso por cima dela.
    expect(alerta).not.toHaveBeenCalled();
  });

  it('o OK depois da busca recusada faz a busca na hora, uma vez só', async () => {
    api.plano.mockResolvedValue({ data: { payload: { situacao: 'pausado' } } });
    montar();
    await flushPromises();
    const repetir = vi.fn();
    await recusadaPelaPausa(PAUSA, { repetir });
    const { atualizar } = usePlanoDaProspeccao();

    atualizar({ situacao: 'pausado' });
    expect(repetir).not.toHaveBeenCalled();
    atualizar({ situacao: 'pagando' });
    atualizar({ situacao: 'pagando' });

    expect(repetir).toHaveBeenCalledTimes(1);
  });

  it('sem faixa na página para levar ao OK, a frase do servidor diz o que fazer', async () => {
    api.plano.mockResolvedValue({ data: { payload: { situacao: 'pausado' } } });

    expect(await recusadaPelaPausa(PAUSA)).toBe(true);

    expect(alerta).toHaveBeenCalledWith('As buscas novas estão em pausa.');
  });

  it('a tela de conferir só mostra a faixa depois da busca recusada', async () => {
    api.plano.mockResolvedValue({ data: { payload: { situacao: 'gratis' } } });
    const wrapper = montar({ soNaRecusa: true });
    await flushPromises();
    expect(wrapper.find('[data-plano-da-prospeccao]').exists()).toBe(false);

    api.plano.mockResolvedValue({ data: { payload: { situacao: 'pausado' } } });
    await recusadaPelaPausa(PAUSA);
    await flushPromises();

    expect(wrapper.find('[data-plano-da-prospeccao]').exists()).toBe(true);
    expect(abrir).toHaveBeenCalledWith('aceitar', { porBusca: true });
  });

  it('quem já paga vê a linha do preço no fim da página, não no alto; a recusa traz a faixa para o alto', async () => {
    api.plano.mockResolvedValue({
      data: { payload: { situacao: 'pagando', aceite: {} } },
    });
    const alto = montar({ parte: 'alto' });
    const fim = montar({ parte: 'fim' });
    await flushPromises();

    expect(alto.find('[data-plano-da-prospeccao]').exists()).toBe(false);
    expect(fim.find('[data-plano-da-prospeccao]').exists()).toBe(true);
    expect(api.plano).toHaveBeenCalledTimes(1);

    api.plano.mockResolvedValue({ data: { payload: { situacao: 'pausado' } } });
    await recusadaPelaPausa(PAUSA);
    await flushPromises();

    expect(alto.find('[data-plano-da-prospeccao]').exists()).toBe(true);
    expect(fim.find('[data-plano-da-prospeccao]').exists()).toBe(false);
  });

  it('a janela fechada sem o OK esquece a busca: um OK dado depois, pela faixa, não a faz', async () => {
    api.plano.mockResolvedValue({ data: { payload: { situacao: 'pausado' } } });
    const wrapper = montar();
    await flushPromises();
    const repetir = vi.fn();
    await recusadaPelaPausa(PAUSA, { repetir });
    await flushPromises();

    wrapper.findComponent({ name: 'PlanoNaPagina' }).vm.$emit('fechada');
    usePlanoDaProspeccao().atualizar({ situacao: 'pagando' });

    expect(repetir).not.toHaveBeenCalled();
  });

  it('quem não administra não guarda a busca recusada para depois', async () => {
    papel.atual = 'agent';
    Element.prototype.scrollIntoView = vi.fn();
    api.plano.mockResolvedValue({ data: { payload: { situacao: 'pausado' } } });
    montar();
    await flushPromises();
    const repetir = vi.fn();
    await recusadaPelaPausa(PAUSA, { repetir });
    await flushPromises();

    usePlanoDaProspeccao().atualizar({ situacao: 'pagando' });

    expect(repetir).not.toHaveBeenCalled();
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
    expect(alerta).toHaveBeenCalledWith('PROSPECCAO_PLANO.BUSCA_RECUSADA');
    const caixa = wrapper.get('[data-plano-da-prospeccao]');
    expect(document.activeElement).toBe(caixa.element);
    expect(caixa.attributes('data-destaque')).toBe('true');
  });

  it('outra página da mesma conta mostra o plano que já tinha enquanto relê, sem a faixa piscar', async () => {
    api.plano.mockResolvedValue({ data: { payload: { situacao: 'gratis' } } });
    sair(montar());
    await flushPromises();
    api.plano.mockReturnValue(new Promise(() => {}));

    const wrapper = montar();
    await flushPromises();

    expect(wrapper.find('[data-plano-na-pagina]').exists()).toBe(true);
  });

  it('o plano de outra conta não sobra na tela', async () => {
    api.plano.mockResolvedValue({ data: { payload: { situacao: 'gratis' } } });
    sair(montar());
    await flushPromises();
    api.accountIdFromRoute = '2';
    api.plano.mockReturnValue(new Promise(() => {}));

    const wrapper = montar();
    await flushPromises();

    expect(wrapper.find('[data-plano-da-prospeccao]').exists()).toBe(false);
  });

  it('a leitura mais velha que chega depois não fica por cima da nova', async () => {
    let velha;
    api.plano
      .mockReturnValueOnce(
        new Promise(r => {
          velha = r;
        })
      )
      .mockResolvedValueOnce({ data: { payload: { situacao: 'pausado' } } });
    const { carregar, plano } = usePlanoDaProspeccao();

    const primeira = carregar();
    await carregar();
    velha({ data: { payload: { situacao: 'gratis' } } });
    await primeira;

    expect(plano.value.situacao).toBe('pausado');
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
