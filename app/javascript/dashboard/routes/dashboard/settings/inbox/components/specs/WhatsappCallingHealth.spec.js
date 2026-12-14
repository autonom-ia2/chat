import { mount } from '@vue/test-utils';
import WhatsappCallingHealth from '../WhatsappCallingHealth.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { inboxId: '7' } }),
}));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ({ value: () => ({ id: 7, name: 'Vendas' }) }),
}));
vi.mock('shared/composables/useLocale', () => ({
  useLocale: () => ({ resolvedLocale: { value: 'pt-BR' } }),
}));

const PREFIX = 'INBOX_MGMT.ACCOUNT_HEALTH.CALLING';

const ButtonStub = {
  props: ['label'],
  emits: ['click'],
  template: '<button @click="$emit(\'click\')">{{ label }}</button>',
};
const AjudaStub = {
  name: 'PedirAjudaPorEmail',
  props: ['caso', 'caixa', 'numero', 'label'],
  template: '<div data-ajuda>{{ caso }}</div>',
};

const mountComponent = (calling = {}, props = {}) =>
  mount(WhatsappCallingHealth, {
    props: {
      calling: {
        meta_status: { status: 'enabled' },
        webhook_subscription: { status: 'configured' },
        eligibility: { status: 'eligible', restrictions: [] },
        ...calling,
      },
      ...props,
    },
    global: {
      stubs: { ButtonV4: ButtonStub, PedirAjudaPorEmail: AjudaStub },
    },
  });

const summary = wrapper => wrapper.get('[data-resumo]').text();

describe('WhatsappCallingHealth', () => {
  afterEach(() => vi.useRealTimers());

  it('answers in one line that calls work, with no step left', () => {
    const wrapper = mountComponent();

    expect(summary(wrapper)).toContain(`${PREFIX}.SUMMARY.OK`);
    expect(wrapper.find('[data-resumo] button').exists()).toBe(false);
    expect(wrapper.find('[data-detalhes]').exists()).toBe(false);
  });

  it('keeps the three checks behind See details', async () => {
    const wrapper = mountComponent();
    await wrapper.get('[data-ver-detalhes]').trigger('click');

    expect(wrapper.get('[data-detalhes]').text()).toContain(
      `${PREFIX}.STATUSES.ENABLED`
    );
    expect(wrapper.get('[data-ver-detalhes]').attributes('aria-expanded')).toBe(
      'true'
    );
  });

  it('offers to turn calls on when they are off', async () => {
    const wrapper = mountComponent({ meta_status: { status: 'disabled' } });

    expect(summary(wrapper)).toContain(`${PREFIX}.SUMMARY.DISABLED`);
    await wrapper.get('[data-resumo] button').trigger('click');
    expect(wrapper.emitted('enableCalling')).toHaveLength(1);
  });

  it('offers to start receiving again when the app is not subscribed', async () => {
    const wrapper = mountComponent({
      webhook_subscription: { status: 'missing', reason: 'app_not_subscribed' },
    });

    expect(summary(wrapper)).toContain(`${PREFIX}.SUMMARY.NOT_ARRIVING`);
    await wrapper.get('[data-resumo] button').trigger('click');
    expect(wrapper.emitted('registerWebhook')).toHaveLength(1);
  });

  it('hands the Meta app adjustment to our team with Ask for help', () => {
    const wrapper = mountComponent({
      webhook_subscription: {
        status: 'missing',
        reason: 'calls_field_missing',
      },
    });

    expect(summary(wrapper)).toContain(`${PREFIX}.SUMMARY.NEEDS_OUR_TEAM`);
    const ajuda = wrapper.findComponent(AjudaStub);
    expect(ajuda.props('caso')).toBe('ligacoes');
    expect(ajuda.props('caixa')).toEqual({ id: 7, name: 'Vendas' });
  });

  it('says the pause ends on its own, with no step', () => {
    const wrapper = mountComponent({
      eligibility: {
        status: 'restricted',
        restrictions: [
          {
            type: 'RESTRICTED_USER_INITIATED_CALLING',
            expires_at: '2027-01-15T10:00:00Z',
          },
        ],
      },
    });

    expect(summary(wrapper)).toContain(`${PREFIX}.SUMMARY.PAUSED`);
    expect(wrapper.find('[data-resumo] button').exists()).toBe(false);
  });

  it('shows the refusal from Meta with Ask for help', () => {
    const wrapper = mountComponent(
      { meta_status: { status: 'disabled' } },
      { enableRefused: true }
    );

    expect(summary(wrapper)).toContain(`${PREFIX}.SUMMARY.REFUSED`);
    expect(wrapper.findComponent(AjudaStub).props('caso')).toBe(
      'ligacoes_recusa'
    );
  });

  it('says once that WhatsApp did not answer and checks again by itself', async () => {
    vi.useFakeTimers();
    const unverified = { status: 'unverified' };
    const wrapper = mountComponent({
      meta_status: unverified,
      webhook_subscription: unverified,
      eligibility: unverified,
    });

    expect(summary(wrapper)).toContain(`${PREFIX}.SUMMARY.NO_ANSWER`);
    await wrapper.get('[data-resumo] button').trigger('click');
    expect(wrapper.emitted('refresh')).toHaveLength(1);

    // A manual tomou o lugar da automática; a próxima é marcada quando a resposta chega.
    vi.advanceTimersByTime(60000);
    expect(wrapper.emitted('refresh')).toHaveLength(1);
    await wrapper.setProps({
      calling: {
        meta_status: unverified,
        webhook_subscription: unverified,
        eligibility: unverified,
      },
    });
    vi.advanceTimersByTime(60000);
    expect(wrapper.emitted('refresh')).toHaveLength(2);
  });

  it('stops promising to check after the retries and offers help', async () => {
    vi.useFakeTimers();
    const unverified = { status: 'unverified' };
    const calling = () => ({
      meta_status: unverified,
      webhook_subscription: unverified,
      eligibility: unverified,
    });
    const wrapper = mountComponent(calling());
    for (let i = 0; i < 5; i += 1) {
      vi.advanceTimersByTime(60000);
      // eslint-disable-next-line no-await-in-loop
      await wrapper.setProps({ calling: calling() });
    }

    expect(summary(wrapper)).toContain(`${PREFIX}.SUMMARY.NO_ANSWER_GAVE_UP`);
    expect(wrapper.findComponent(AjudaStub).exists()).toBe(true);
  });

  it('starts over when the person taps Check now after giving up', async () => {
    vi.useFakeTimers();
    const unverified = { status: 'unverified' };
    const calling = () => ({
      meta_status: unverified,
      webhook_subscription: unverified,
      eligibility: unverified,
    });
    const wrapper = mountComponent(calling());
    for (let i = 0; i < 5; i += 1) {
      vi.advanceTimersByTime(60000);
      // eslint-disable-next-line no-await-in-loop
      await wrapper.setProps({ calling: calling() });
    }
    await wrapper.get('[data-resumo] button').trigger('click');

    expect(summary(wrapper)).toContain(`${PREFIX}.SUMMARY.NO_ANSWER`);
    expect(summary(wrapper)).not.toContain('GAVE_UP');
  });

  it('says the server asks again by itself instead of offering to turn on', () => {
    const wrapper = mountComponent(
      { meta_status: { status: 'disabled' } },
      { enableRetryAt: '2026-12-19T21:36:00Z' }
    );

    expect(summary(wrapper)).toContain(`${PREFIX}.SUMMARY.RETRYING`);
    expect(wrapper.find('[data-resumo] button').exists()).toBe(false);
  });

  it('ignores an old refusal once Meta has calls on', () => {
    const wrapper = mountComponent({}, { enableRefused: true });

    expect(summary(wrapper)).toContain(`${PREFIX}.SUMMARY.OK`);
  });
});
