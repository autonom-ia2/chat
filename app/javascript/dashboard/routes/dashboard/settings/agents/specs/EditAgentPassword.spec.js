import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { flushPromises, shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import EditAgent from '../EditAgent.vue';
import PasswordSteps from '../PasswordSteps.vue';
import Auth from '../../../../../api/auth';
import { copyTextToClipboard } from 'shared/helpers/clipboard';

vi.mock('../../../../../api/auth', () => ({
  default: { resetPassword: vi.fn(() => Promise.resolve()) },
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: vi.fn() }),
  useMapGetter: () => ref({}),
}));
vi.mock('../useAgentRoleChoices', () => ({
  useAgentRoleChoices: () => ({ roles: ref([]), roleChoices: ref([]) }),
}));
vi.mock('vue-i18n', async importOriginal => ({
  ...(await importOriginal()),
  useI18n: () => ({
    t: (key, params = {}) => [key, ...Object.values(params)].join(' '),
  }),
}));
vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: vi.fn(() => Promise.resolve()),
}));

const global = {
  mocks: { $t: key => key },
  stubs: { 'woot-modal-header': true },
};

describe('EditAgent password button', () => {
  beforeEach(() => {
    window.chatwootConfig = { autonomiaSsoEnabled: 'true' };
  });

  afterEach(() => {
    vi.clearAllMocks();
  });

  const clickReset = async loginEmail => {
    const wrapper = shallowMount(EditAgent, {
      props: { id: 1, name: 'Ana', email: 'ana@example.com', loginEmail },
      global,
    });
    await wrapper
      .find('[data-testid="reset_password_button"]')
      .trigger('click');
    await flushPromises();
    return wrapper;
  };

  it('shows the steps to whoever signs in through the single sign-on', async () => {
    const wrapper = await clickReset('ana.login@example.com');

    expect(Auth.resetPassword).not.toHaveBeenCalled();
    expect(wrapper.findComponent(PasswordSteps).props()).toEqual({
      name: 'Ana',
      loginEmail: 'ana.login@example.com',
    });
    expect(wrapper.find('[data-testid="reset_password_button"]').exists()).toBe(
      false
    );
  });

  it.each([undefined, null, ''])(
    'keeps sending the email to an agent without single sign-on (%s)',
    async loginEmail => {
      const wrapper = await clickReset(loginEmail);

      expect(Auth.resetPassword).toHaveBeenCalledWith({
        email: 'ana@example.com',
      });
      expect(wrapper.findComponent(PasswordSteps).exists()).toBe(false);
    }
  );

  it('keeps sending the email when the installation has no single sign-on', async () => {
    window.chatwootConfig = { autonomiaSsoEnabled: 'false' };
    const wrapper = await clickReset('ana.login@example.com');

    expect(Auth.resetPassword).toHaveBeenCalledOnce();
    expect(wrapper.findComponent(PasswordSteps).exists()).toBe(false);
  });

  it('copies the numbered steps with the link and the login email', async () => {
    const wrapper = shallowMount(PasswordSteps, {
      props: { name: 'Ana', loginEmail: 'ana.login@example.com' },
      global,
    });
    await wrapper.find('[data-testid="copy_password_steps"]').trigger('click');

    const message = copyTextToClipboard.mock.calls[0][0];
    expect(message.split('\n')).toHaveLength(8);
    expect(message).toContain(
      `${window.location.origin}/auth/autonomia?prompt=login`
    );
    expect(message).toContain('ana.login@example.com');
  });
});
