import { nextTick } from 'vue';
import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import ImapSettings from '../ImapSettings.vue';

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

const inbox = {
  id: 1,
  imap_enabled: true,
  smtp_enabled: true,
  imap_address: 'imap.example.com',
  imap_port: 993,
  imap_login: 'support@example.com',
  imap_password: 'password',
  imap_enable_ssl: true,
  imap_authentication: 'plain',
};

const montar = ({ updateInboxIMAP = vi.fn(), enabledFlags = [] } = {}) =>
  shallowMount(ImapSettings, {
    props: { inbox },
    global: {
      plugins: [
        createStore({
          getters: {
            'inboxes/getUIFlags': () => ({ isUpdatingIMAP: false }),
            getCurrentAccountId: () => 1,
            'accounts/isFeatureEnabledonAccount': () => (_accountId, flag) =>
              enabledFlags.includes(flag),
          },
          actions: {
            'inboxes/updateInboxIMAP': updateInboxIMAP,
          },
        }),
      ],
      mocks: { $t: key => key },
      stubs: {
        SettingsFieldSection: {
          template: '<section><slot /></section>',
        },
        'woot-input': true,
      },
    },
  });

describe('ImapSettings', () => {
  it('disables IMAP without changing the SMTP configuration', async () => {
    const updateInboxIMAP = vi.fn();
    const wrapper = montar({ updateInboxIMAP });

    await nextTick();
    await wrapper.findComponent(Checkbox).vm.$emit('update:modelValue', false);
    await wrapper.find('form').trigger('submit');

    expect(updateInboxIMAP).toHaveBeenCalledOnce();
    expect(updateInboxIMAP.mock.calls[0][1]).toEqual({
      id: 1,
      formData: false,
      channel: {
        imap_enabled: false,
        imap_address: 'imap.example.com',
        imap_port: 993,
        imap_login: 'support@example.com',
        imap_password: 'password',
        imap_enable_ssl: true,
        imap_authentication: 'plain',
      },
    });
  });

  // #1870
  it('explains that read status only syncs through IMAP when the flag is on', () => {
    const wrapper = montar({ enabledFlags: ['email_lido_sincronizado'] });

    expect(wrapper.find('[data-test="imap-read-sync-help"]').text()).toBe(
      'INBOX_MGMT.IMAP.READ_SYNC_HELP'
    );
  });

  it('hides the read status note when the flag is off', () => {
    const wrapper = montar();

    expect(wrapper.find('[data-test="imap-read-sync-help"]').exists()).toBe(
      false
    );
  });
});
