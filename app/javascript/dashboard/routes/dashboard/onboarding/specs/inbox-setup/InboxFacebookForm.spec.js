import { flushPromises, mount } from '@vue/test-utils';
import { ref, nextTick } from 'vue';
import InboxFacebookForm from '../../inbox-setup/InboxFacebookForm.vue';
import { useFacebookPageConnect } from 'dashboard/composables/useFacebookPageConnect';
import { useAlert } from 'dashboard/composables';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/store/utils/api', () => ({
  parseAPIErrorResponse: vi.fn(),
}));
vi.mock('dashboard/composables/useFacebookPageConnect', () => ({
  useFacebookPageConnect: vi.fn(),
}));

const { dispatch } = vi.hoisted(() => ({ dispatch: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
}));

const NextButtonStub = {
  props: ['label', 'disabled', 'isLoading'],
  emits: ['click'],
  template: `<button :disabled="disabled" @click="$emit('click')">{{ label }}</button>`,
};
const ComboBoxStub = {
  props: ['modelValue', 'options'],
  emits: ['update:modelValue'],
  template: '<div data-test="combobox" />',
};

const PAGES = [
  { id: 'p1', name: 'Page One', access_token: 'pt1' },
  { id: 'p2', name: 'Page Two', access_token: 'pt2', exists: true },
];

const LAUNCH = 'ONBOARDING_INBOX_SETUP.CHANNELS_DIALOG.FACEBOOK_LAUNCH';
const CONNECT = 'ONBOARDING_INBOX_SETUP.CHANNELS_DIALOG.CONNECT';

let loginAndFetchPages;
let preloadSdk;

const mountForm = () =>
  mount(InboxFacebookForm, {
    global: {
      stubs: {
        NextButton: NextButtonStub,
        ComboBox: ComboBoxStub,
        Spinner: true,
      },
    },
  });

const clickButton = (wrapper, label) =>
  wrapper
    .findAll('button')
    .find(button => button.text() === label)
    .trigger('click');

beforeEach(() => {
  vi.clearAllMocks();
  preloadSdk = vi.fn().mockResolvedValue();
  loginAndFetchPages = vi.fn();
  useFacebookPageConnect.mockReturnValue({
    isAuthenticating: ref(false),
    preloadSdk,
    loginAndFetchPages,
  });
  dispatch.mockResolvedValue({ id: 1 });
});

describe('InboxFacebookForm', () => {
  it('preloads the SDK on mount', () => {
    mountForm();
    expect(preloadSdk).toHaveBeenCalled();
  });

  it('lists only connectable pages and creates an inbox for the selected one', async () => {
    loginAndFetchPages.mockResolvedValue({
      userAccessToken: 'tok',
      pages: PAGES,
    });
    const wrapper = mountForm();

    await clickButton(wrapper, LAUNCH);
    await flushPromises();
    await nextTick();

    // p2 is already connected (exists), so only p1 is offered.
    const combobox = wrapper.findComponent(ComboBoxStub);
    expect(combobox.props('options')).toEqual([
      { value: 'p1', label: 'Page One' },
    ]);

    combobox.vm.$emit('update:modelValue', 'p1');
    await nextTick();

    await clickButton(wrapper, CONNECT);
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('inboxes/createFBChannel', {
      user_access_token: 'tok',
      page_access_token: 'pt1',
      page_id: 'p1',
      inbox_name: 'Page One',
    });
    expect(wrapper.emitted('created')).toBeTruthy();
  });

  it('shows the empty state when every page is already connected', async () => {
    loginAndFetchPages.mockResolvedValue({
      userAccessToken: 'tok',
      pages: [
        { id: 'p2', name: 'Page Two', access_token: 'pt2', exists: true },
      ],
    });
    const wrapper = mountForm();

    await clickButton(wrapper, LAUNCH);
    await flushPromises();
    await nextTick();

    expect(wrapper.text()).toContain(
      'ONBOARDING_INBOX_SETUP.CHANNELS_DIALOG.FACEBOOK_NO_PAGES'
    );
    expect(wrapper.find('[data-test="combobox"]').exists()).toBe(false);
  });

  it('shows an error when the connection fails', async () => {
    loginAndFetchPages.mockRejectedValue(new Error('boom'));
    const wrapper = mountForm();

    await clickButton(wrapper, LAUNCH);
    await flushPromises();
    await nextTick();

    expect(wrapper.text()).toContain(
      'ONBOARDING_INBOX_SETUP.CHANNELS_DIALOG.FACEBOOK_ERROR'
    );
    expect(dispatch).not.toHaveBeenCalled();
  });

  it('stays on the connect prompt without an error when cancelled', async () => {
    loginAndFetchPages.mockResolvedValue(null);
    const wrapper = mountForm();

    await clickButton(wrapper, LAUNCH);
    await flushPromises();
    await nextTick();

    expect(wrapper.text()).not.toContain(
      'ONBOARDING_INBOX_SETUP.CHANNELS_DIALOG.FACEBOOK_ERROR'
    );
    // Launch button is still available to retry.
    expect(
      wrapper.findAll('button').some(button => button.text() === LAUNCH)
    ).toBe(true);
  });
});

// #3911: conectar_facebook_novo. The cases above run with the flag off, as on main.
describe('InboxFacebookForm with conectar_facebook_novo', () => {
  const mountWith = props =>
    mount(InboxFacebookForm, {
      props,
      global: {
        stubs: {
          NextButton: NextButtonStub,
          ComboBox: ComboBoxStub,
          Spinner: true,
        },
      },
    });
  describe('when the Page is not created', () => {
    const failWith = async (data, status = 422, props = { newFlow: true }) => {
      loginAndFetchPages.mockResolvedValue({
        userAccessToken: 'tok',
        pages: PAGES,
      });
      const error = Object.assign(new Error('Request failed'), {
        response: { status, data },
      });
      dispatch.mockRejectedValue(error);
      const wrapper = mountWith(props);
      await clickButton(wrapper, LAUNCH);
      await flushPromises();
      wrapper.findComponent(ComboBoxStub).vm.$emit('update:modelValue', 'p1');
      await nextTick();
      await clickButton(wrapper, CONNECT);
      await flushPromises();
      return wrapper;
    };

    it('says how to go on when the server did not create it', async () => {
      const wrapper = await failWith({ error_code: 'nao_criou' });
      expect(wrapper.find('[role="alert"]').text()).toBe(
        'ONBOARDING_INBOX_SETUP.CHANNELS_DIALOG.FACEBOOK_NOT_CREATED'
      );
      expect(useAlert).not.toHaveBeenCalled();
      // Another Page does not inherit the reason.
      wrapper.findComponent(ComboBoxStub).vm.$emit('update:modelValue', 'p3');
      await nextTick();
      expect(wrapper.find('[role="alert"]').exists()).toBe(false);
      expect(wrapper.emitted('created')).toBeFalsy();
    });

    it('a Page that is already an inbox counts as connected', async () => {
      const wrapper = await failWith({ error_code: 'pagina_ja_conectada' });
      expect(useAlert).toHaveBeenCalledWith(
        'ONBOARDING_INBOX_SETUP.CHANNELS_DIALOG.FACEBOOK_ALREADY_CONNECTED'
      );
      expect(wrapper.emitted('created')).toHaveLength(1);
    });

    it('never shows the sentence the server sent, which comes in English', async () => {
      const wrapper = await failWith(
        { error: 'Could not reach Facebook. Please try again.' },
        503
      );
      expect(wrapper.find('[role="alert"]').text()).toBe(
        'ONBOARDING_INBOX_SETUP.CHANNELS_DIALOG.FACEBOOK_NOT_CREATED'
      );
    });

    it('tells when the plan has no room for another channel', async () => {
      const wrapper = await failWith({ message: 'limit' }, 402);
      expect(wrapper.find('[role="alert"]').text()).toBe(
        'ONBOARDING_INBOX_SETUP.CHANNELS_DIALOG.FACEBOOK_LIMIT'
      );
    });
  });

  it('with the flag off, a failure is the toast from before and nothing else', async () => {
    const { parseAPIErrorResponse } = await import('dashboard/store/utils/api');
    parseAPIErrorResponse.mockReturnValueOnce('Server sentence');
    loginAndFetchPages.mockResolvedValue({
      userAccessToken: 'tok',
      pages: PAGES,
    });
    dispatch.mockRejectedValue(
      Object.assign(new Error('Request failed'), {
        response: { status: 422, data: { error_code: 'pagina_ja_conectada' } },
      })
    );
    const wrapper = mountForm();
    await clickButton(wrapper, LAUNCH);
    await flushPromises();
    wrapper.findComponent(ComboBoxStub).vm.$emit('update:modelValue', 'p1');
    await nextTick();
    await clickButton(wrapper, CONNECT);
    await flushPromises();
    expect(useAlert).toHaveBeenCalledWith('Server sentence');
    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    expect(wrapper.emitted('created')).toBeFalsy();
  });
});
