import { mount } from '@vue/test-utils';
import { emitter } from 'shared/helpers/mitt';
import SnackbarContainer from '../SnackbarContainer.vue';

const rota = { name: 'contacts_dashboard_index', query: {} };
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('vue-router', () => ({ useRoute: () => rota }));
vi.mock(
  'dashboard/components-next/Conversation/ListaDeConversas/useListaNova',
  () => ({ useListaNova: () => ({ value: false }) })
);

// #2206 — abaixo de 640 px o aviso fica embaixo, acima do botão flutuante do menu (bottom-4, ~48 px de altura);
// do sm (640 px) para cima, continua no topo, como sempre.
// Guarda de classe: o jsdom não aplica CSS; a posição real está nos prints de 390 e 1440 do PR.
describe('SnackbarContainer (#2206)', () => {
  let wrapper;
  afterEach(() => wrapper?.unmount());
  const classes = () => {
    wrapper = mount(SnackbarContainer, {
      global: { stubs: { WootSnackbar: true } },
    });
    return wrapper.find('[popover]').classes();
  };

  it('no celular, ancora embaixo, acima do lugar do botão do menu', () => {
    expect(classes()).toEqual(
      expect.arrayContaining(['bottom-20', 'top-auto'])
    );
    expect(classes()).not.toContain('top-4');
  });

  it('na conversa aberta (sem botão do menu, caixa de resposta embaixo), fica no topo', () => {
    rota.name = 'inbox_conversation';
    expect(classes()).toContain('top-4');
    expect(classes()).not.toContain('bottom-20');
    rota.name = 'contacts_dashboard_index';
  });

  it('do sm para cima, volta ao topo como antes', () => {
    expect(classes()).toEqual(
      expect.arrayContaining(['sm:top-4', 'sm:bottom-auto'])
    );
  });

  it('atributo posto de fora vai para o balão (#3363)', () => {
    wrapper = mount(SnackbarContainer, {
      attrs: { 'data-marca': '' },
      global: { stubs: { WootSnackbar: true } },
    });
    expect(wrapper.findAll('[data-marca]')).toHaveLength(1);
    expect(wrapper.find('[data-marca]').attributes('popover')).toBe('manual');
  });

  it('o leitor de tela anuncia o aviso por uma região que já estava na página (#3363)', async () => {
    classes();
    const regiao = wrapper.find('[role="status"]');
    expect(regiao.text()).toBe('');
    emitter.emit('newToastMessage', { message: 'Conversa fixada' });
    await wrapper.vm.$nextTick();
    expect(wrapper.find('[role="status"]').element).toBe(regiao.element);
    expect(regiao.text()).toBe('Conversa fixada');
    emitter.emit('newToastMessage', { message: 'Conversa desafixada' });
    await wrapper.vm.$nextTick();
    expect(regiao.text()).toBe('Conversa desafixada');
  });
});
