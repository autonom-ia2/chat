// #3790 — o horário de sempre (sem a flag horario_unico_caixa) travado para quem só vê o canal: o editor rico da mensagem
// de fora do horário não aceita texto nem abre os seletores (variáveis, respostas prontas, emoji), que vão para o body e
// escapam do fieldset. Montagem de verdade, com o editor real.
import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import WeeklyAvailability from '../WeeklyAvailability.vue';

withFullI18n('pt_BR');
Element.prototype.scrollIntoView = () => {};
vi.mock('dashboard/composables/useCaptain', () => ({
  useCaptain: () => ({ captainTasksEnabled: { value: false } }),
}));
// jsdom não tem layout; o ProseMirror mede o cursor pelos retângulos do Range.
const zero = { top: 0, bottom: 0, left: 0, right: 0, width: 0, height: 0 };
Range.prototype.getClientRects = () => [zero];
Range.prototype.getBoundingClientRect = () => zero;

const CAIXA = {
  id: 7,
  name: 'WhatsApp Loja Centro',
  channel_type: 'Channel::Api',
  working_hours_enabled: true,
  timezone: 'America/Sao_Paulo',
  out_of_office_message: 'Voltamos às 9h.',
  working_hours: [
    { day_of_week: 0, closed_all_day: true },
    ...[1, 2, 3, 4, 5].map(dia => ({
      day_of_week: dia,
      closed_all_day: false,
      open_all_day: false,
      open_hour: 9,
      open_minutes: 0,
      close_hour: 18,
      close_minutes: 0,
    })),
    { day_of_week: 6, closed_all_day: true },
  ],
};

const montar = ({ travado }) => {
  const store = createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getCurrentRole: () => 'agent',
      getCurrentUser: () => ({ id: 1, accounts: [] }),
      getCurrentCustomRoleId: () => null,
      'accounts/isFeatureEnabledonAccount': () => () => false,
      'accounts/getAccount': () => () => ({ id: 1 }),
      'inboxes/getUIFlags': () => ({ isUpdating: false }),
      getUISettings: () => ({}),
      'globalConfig/get': () => ({}),
      'accounts/isRTL': () => false,
      'agents/getVerifiedAgents': () => [],
      'teams/getTeams': () => [],
      getCurrentUserID: () => 1,
    },
  });
  store.dispatch = vi.fn().mockResolvedValue();
  return mount(WeeklyAvailability, {
    props: { inbox: CAIXA, travado },
    attachTo: document.body,
    global: { plugins: [store] },
  });
};

describe('WeeklyAvailability travado (#3790)', () => {
  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('quem só vê não escreve na mensagem nem abre os seletores do editor', async () => {
    const wrapper = montar({ travado: true });
    await flushPromises();
    const editor = wrapper.find('[contenteditable]');
    expect(editor.exists()).toBe(true);
    expect(editor.attributes('contenteditable')).toBe('false');

    // "{{" abriria as variáveis e "/" as respostas prontas, num menu que vai para o body.
    await editor.trigger('keydown', { key: '{' });
    await editor.trigger('keydown', { key: '/' });
    await flushPromises();
    ['VariableList', 'CannedResponse', 'KeyboardEmojiSelector'].forEach(name =>
      expect(wrapper.findComponent({ name }).exists()).toBe(false)
    );
    expect(wrapper.text()).toContain('Voltamos às 9h.');
  });

  it('quem só vê não muda a chave, o fuso, os dias nem as horas', async () => {
    const wrapper = montar({ travado: true });
    await flushPromises();
    expect(
      wrapper.find('button[role="switch"]').attributes('disabled')
    ).toBeDefined();
    wrapper.findAll('input[type="checkbox"]').forEach(caixa => {
      expect(caixa.attributes('disabled')).toBeDefined();
    });
    const botoes = wrapper
      .findAll('button')
      .filter(botao => botao.attributes('type') !== 'submit');
    expect(botoes.length).toBeGreaterThan(5);
    // Sem o "Atualizar" travado no pé: não há o que salvar.
    expect(wrapper.find('button[type="submit"]').exists()).toBe(false);
    botoes.forEach(botao => {
      expect(botao.attributes('disabled')).toBeDefined();
    });
  });

  it('quem muda escreve e escolhe como sempre', async () => {
    const wrapper = montar({ travado: false });
    await flushPromises();
    expect(
      wrapper.find('[contenteditable]').attributes('contenteditable')
    ).toBe('true');
    wrapper.findAll('input[type="checkbox"]').forEach(caixa => {
      expect(caixa.attributes('disabled')).toBeUndefined();
    });
    expect(
      wrapper.find('button[role="switch"]').attributes('disabled')
    ).toBeUndefined();
  });
});
