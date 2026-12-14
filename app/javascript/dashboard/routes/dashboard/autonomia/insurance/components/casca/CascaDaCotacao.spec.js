import { describe, it, expect, vi, beforeEach } from 'vitest';
import { flushPromises, mount } from '@vue/test-utils';
import AutonomiaInsuranceAPI from 'dashboard/api/autonomiaInsurance';
import CascaDaCotacao from './CascaDaCotacao.vue';
import { usePlanoDaCotacao } from '../plano/usePlanoDaCotacao';

vi.mock('dashboard/api/autonomiaInsurance', () => ({
  default: {
    getQuoteAgent: vi.fn(),
    getConnection: vi.fn(),
    getMeasurement: vi.fn(),
  },
}));

beforeEach(() => {
  vi.clearAllMocks();
  usePlanoDaCotacao().marcarBloqueada(false);
  AutonomiaInsuranceAPI.getQuoteAgent.mockResolvedValue({
    data: { payload: null },
  });
  AutonomiaInsuranceAPI.getConnection.mockResolvedValue({
    data: { payload: { status: 'ready' } },
  });
});

// #3703/#3704 — a casca: o topo e o corpo da aba escolhida, a faixa entre o topo e as abas, e as abas.
const montar = (aba, slots = {}) =>
  mount(CascaDaCotacao, {
    props: { aba },
    slots,
    global: {
      stubs: {
        TopoDoAgente: {
          template: '<div data-topo-agente><slot name="plano" /></div>',
        },
        CorpoDoAgente: { template: '<div data-corpo-agente />' },
        TopoDaConexao: {
          template: '<div data-topo-conexao><slot name="plano" /></div>',
        },
        CorpoDaConexao: { template: '<div data-corpo-conexao />' },
      },
    },
  });

describe('CascaDaCotacao', () => {
  it('aba Agente: o topo e o corpo do agente, a aba marcada', () => {
    const wrapper = montar('agente');

    expect(wrapper.find('[data-topo-agente]').exists()).toBe(true);
    expect(wrapper.find('[data-corpo-agente]').exists()).toBe(true);
    expect(wrapper.find('[data-corpo-conexao]').exists()).toBe(false);
    expect(wrapper.get('[data-aba="agente"]').attributes('aria-current')).toBe(
      'page'
    );
  });

  it('aba Conexão: o topo e o corpo da conexão; trocar avisa a página', async () => {
    const wrapper = montar('conexao', { plano: '<div data-plano />' });

    expect(wrapper.find('[data-topo-conexao]').exists()).toBe(true);
    expect(wrapper.find('[data-corpo-conexao]').exists()).toBe(true);
    expect(wrapper.find('[data-corpo-agente]').exists()).toBe(false);
    expect(
      wrapper.get('[data-topo-conexao]').find('[data-plano]').exists()
    ).toBe(true);
    await wrapper.get('[data-aba="agente"]').trigger('click');
    expect(wrapper.emitted('trocar')).toEqual([['agente']]);
  });

  it('Cotação suspensa: nas duas abas, o topo diz isso, sem o topo do agente nem o da conexão', () => {
    usePlanoDaCotacao().marcarBloqueada(true);
    ['agente', 'conexao'].forEach(aba => {
      const wrapper = montar(aba, { plano: '<div data-plano />' });
      const topo = wrapper.get('[data-topo-da-suspensao]');

      expect(topo.get('h1').text()).toBe('INSURANCE.PLANO.SUSPENSA.TITULO');
      expect(topo.find('[data-plano]').exists()).toBe(true);
      expect(wrapper.find('[data-topo-agente]').exists()).toBe(false);
      expect(wrapper.find('[data-topo-conexao]').exists()).toBe(false);
    });
  });

  it('lê o agente ao abrir; voltando à aba Agente, relê agente e conexão em silêncio (o que mudou na Conexão aparece)', async () => {
    AutonomiaInsuranceAPI.getQuoteAgent.mockResolvedValue({
      data: { payload: { name: 'Lia', specialists: [] } },
    });
    const wrapper = montar('conexao');
    await flushPromises();
    expect(AutonomiaInsuranceAPI.getQuoteAgent).toHaveBeenCalledTimes(1);
    expect(AutonomiaInsuranceAPI.getConnection).toHaveBeenCalledTimes(1);

    await wrapper.setProps({ aba: 'agente' });
    await flushPromises();
    expect(AutonomiaInsuranceAPI.getQuoteAgent).toHaveBeenCalledTimes(2);
    expect(AutonomiaInsuranceAPI.getConnection).toHaveBeenCalledTimes(2);
    wrapper.unmount();
  });

  it('a faixa fica entre o topo e as abas; o plano vai para o topo', () => {
    const wrapper = montar('agente', {
      faixa: '<div data-faixa />',
      plano: '<div data-plano />',
    });
    const html = wrapper.html();

    expect(html.indexOf('data-topo-agente')).toBeLessThan(
      html.indexOf('data-faixa')
    );
    expect(html.indexOf('data-faixa')).toBeLessThan(
      html.indexOf('data-abas-da-cotacao')
    );
    expect(
      wrapper.get('[data-topo-agente]').find('[data-plano]').exists()
    ).toBe(true);
  });
});
