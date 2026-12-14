import { mount } from '@vue/test-utils';
import ListaCabecalho from '../ListaCabecalho.vue';
import ChipDoStatus from '../ChipDoStatus.vue';
import { criarI18n } from './apoio';

const dispatch = vi.fn();
const updateUISettings = vi.fn();
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ uiSettings: { value: {} }, updateUISettings }),
}));

const i18n = criarI18n({
  CHAT_LIST: {
    SORT_ORDER_ITEMS: { priority_desc: { TEXT: 'Prioridade: Altas primeiro' } },
  },
});

const montar = (props = {}) =>
  mount(ListaCabecalho, {
    props: {
      pageTitle: 'Conversas',
      activeStatus: 'open',
      activeSortBy: 'last_activity_at_desc',
      ...props,
    },
    global: { plugins: [i18n] },
    attachTo: document.body,
  });

const escolher = async (wrapper, seletor, texto) => {
  await wrapper.find(`${seletor} button`).trigger('click');
  const opcao = wrapper
    .findAll(`${seletor} li[role="option"]`)
    .find(li => li.text() === texto);
  await opcao.trigger('click');
};

describe('ListaCabecalho (#2202)', () => {
  beforeAll(() => {
    Element.prototype.scrollIntoView = vi.fn();
  });
  beforeEach(() => {
    dispatch.mockClear();
    updateUISettings.mockClear();
  });

  it('dois botões com palavra: "Recentes" e "Filtrar", sem <select>', () => {
    const wrapper = montar();
    expect(wrapper.find('[data-botao-ordem] button').text()).toBe('Recentes');
    expect(wrapper.find('[data-botao-filtrar] button').text()).toBe('Filtrar');
    expect(wrapper.find('select').exists()).toBe(false);
    wrapper.unmount();
  });

  it('"Filtrar" > "Adiadas" manda status=snoozed num toque', async () => {
    const wrapper = montar();
    await escolher(wrapper, '[data-botao-filtrar]', 'Adiadas');
    expect(wrapper.emitted('basicFilterChange')).toEqual([
      ['snoozed', 'status'],
    ]);
    expect(dispatch).toHaveBeenCalledWith('setChatStatusFilter', 'snoozed');
    wrapper.unmount();
  });

  it('"Mais filtros…" abre o filtro avançado e não muda o status', async () => {
    const wrapper = montar();
    await escolher(wrapper, '[data-botao-filtrar]', 'Mais filtros…');
    expect(wrapper.emitted('filtersModal')).toHaveLength(1);
    expect(wrapper.emitted('basicFilterChange')).toBeUndefined();
    wrapper.unmount();
  });

  it('"Quem espera há mais tempo" troca a ordem e mostra a linha de ajuda', async () => {
    const wrapper = montar();
    await escolher(wrapper, '[data-botao-ordem]', 'Quem espera há mais tempo');
    expect(wrapper.emitted('basicFilterChange')).toEqual([
      ['waiting_since_asc', 'sort'],
    ]);
    await wrapper.setProps({ activeSortBy: 'waiting_since_asc' });
    expect(wrapper.find('[data-botao-ordem] button').text()).toBe(
      'Quem espera'
    );
    expect(wrapper.find('[data-ajuda-da-ordem]').exists()).toBe(true);
    wrapper.unmount();
  });

  it('com conversa parada no topo, a linha de ajuda oferece os últimos 30 dias', async () => {
    const wrapper = montar({ activeSortBy: 'waiting_since_asc' });
    expect(wrapper.find('[data-ver-ultimos-30-dias]').exists()).toBe(false);
    await wrapper.setProps({ temParadaNoTopo: true });
    const link = wrapper.find('[data-ver-ultimos-30-dias]');
    expect(link.text()).toBe('Ver só conversas dos últimos 30 dias');
    await link.trigger('click');
    expect(wrapper.emitted('verUltimos30Dias')).toHaveLength(1);
    wrapper.unmount();
  });

  it('quem tinha outra ordem guardada continua nela, com o nome dela', () => {
    const wrapper = montar({ activeSortBy: 'priority_desc' });
    expect(wrapper.find('[data-botao-ordem] button').text()).toBe(
      'Prioridade: Altas primeiro'
    );
    wrapper.unmount();
  });

  it('#3901: "Filtrar" > "Últimos 7 dias" pede o período, sem mudar o status', async () => {
    const wrapper = montar();
    await escolher(wrapper, '[data-botao-filtrar]', 'Últimos 7 dias');
    expect(wrapper.emitted('periodo')).toEqual([['7']]);
    expect(wrapper.emitted('basicFilterChange')).toBeUndefined();
    wrapper.unmount();
  });

  it('#3901: "Escolher as datas…" abre o calendário', async () => {
    const wrapper = montar();
    await escolher(wrapper, '[data-botao-filtrar]', 'Escolher as datas…');
    expect(wrapper.emitted('escolherDatas')).toHaveLength(1);
    expect(wrapper.emitted('periodo')).toBeUndefined();
    wrapper.unmount();
  });

  it('#3901: com período, um ✓ em cada seção e o selo "1" no botão', async () => {
    const wrapper = montar({ periodo: 'hoje' });
    expect(wrapper.find('[data-botao-filtrar] [data-selo]').text()).toBe('1');
    await wrapper.find('[data-botao-filtrar] button').trigger('click');
    const marcadas = wrapper
      .findAll('[data-botao-filtrar] li[aria-checked="true"]')
      .map(li => li.text());
    expect(marcadas).toEqual(['Abertas', 'Hoje']);
    wrapper.unmount();
  });

  it('#3901: datas escolhidas marcam "Escolher as datas…"', async () => {
    const wrapper = montar({
      periodo: { de: '2026-12-07', ate: '2026-12-14' },
    });
    await wrapper.find('[data-botao-filtrar] button').trigger('click');
    const marcadas = wrapper
      .findAll('[data-botao-filtrar] li[aria-checked="true"]')
      .map(li => li.text());
    expect(marcadas).toEqual(['Abertas', 'Escolher as datas…']);
    wrapper.unmount();
  });

  it('#3901: guardar a ordem não apaga o período guardado', async () => {
    const wrapper = montar();
    await escolher(wrapper, '[data-botao-ordem]', 'Mais antigas primeiro');
    expect(updateUISettings).toHaveBeenCalledWith({
      conversations_filter_by: expect.objectContaining({
        order_by: 'last_activity_at_asc',
      }),
    });
    wrapper.unmount();
  });

  it('o ✕ do chip volta para as abertas', async () => {
    const wrapper = montar({ activeStatus: 'snoozed' });
    wrapper.vm.voltarParaAbertas();
    expect(wrapper.emitted('basicFilterChange')).toEqual([['open', 'status']]);
    wrapper.unmount();
  });
});

describe('ChipDoStatus (#2202)', () => {
  it('"Adiadas ✕" e "Resolvidas ✕"; o ✕ pede para voltar às abertas', async () => {
    const chip = status =>
      mount(ChipDoStatus, { props: { status }, global: { plugins: [i18n] } });
    expect(chip('snoozed').text()).toBe('Adiadas');
    expect(chip('resolved').text()).toBe('Resolvidas');
    const adiadas = chip('snoozed');
    await adiadas.find('button').trigger('click');
    expect(adiadas.emitted('limpar')).toHaveLength(1);
  });

  it('"Pendentes ✕" e "Todos os status ✕": todo status fora das abertas tem nome', () => {
    const chip = status =>
      mount(ChipDoStatus, { props: { status }, global: { plugins: [i18n] } });
    expect(chip('pending').text()).toBe('Pendentes');
    expect(chip('all').text()).toBe('Todos os status');
  });
});
