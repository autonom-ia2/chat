import { ref } from 'vue';
import { mount, shallowMount, flushPromises } from '@vue/test-utils';
import CustomerSatisfactionPage from '../CustomerSatisfactionPage.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';
import Editor from 'dashboard/components-next/Editor/Editor.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

// #3669 PR 0: a new survey starts in the panel's language; a survey that is already set up keeps its own text,
// language and Meta template.
const { panelLocale, dispatch, alert, whatsApp } = vi.hoisted(() => ({
  panelLocale: { value: 'pt_BR' },
  dispatch: vi.fn(),
  alert: vi.fn(),
  whatsApp: { value: true },
}));

vi.mock('vue-i18n', async importOriginal => ({
  ...(await importOriginal()),
  useI18n: () => ({ t: key => key, locale: ref(panelLocale.value) }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
  useMapGetter: () => ref([]),
}));
vi.mock('dashboard/composables/useInbox', () => ({
  useInbox: () => ({
    isAWhatsAppChannel: ref(whatsApp.value),
    isATwilioWhatsAppChannel: ref(false),
  }),
}));
vi.mock('dashboard/composables/useCaptain', () => ({
  useCaptain: () => ({ captainEnabled: ref(false) }),
}));

const mountPage = inbox =>
  shallowMount(CustomerSatisfactionPage, {
    props: { inbox: { id: 7, ...inbox } },
    global: {
      renderStubDefaultSlot: true,
      stubs: {
        SettingsToggleSection: {
          template: '<div><slot name="editor" /></div>',
        },
      },
    },
  });

// Upstream 4.20.3 (#3617): the response window is an Input too, so the button text is found by its label.
const buttonText = wrapper =>
  wrapper
    .findAllComponents(Input)
    .find(input => input.props('label') === 'INBOX_MGMT.CSAT.BUTTON_TEXT.LABEL')
    .props('modelValue');
const templateLanguage = wrapper =>
  wrapper.findComponent(ComboBox).props('modelValue');

describe('CustomerSatisfactionPage defaults', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    whatsApp.value = true;
    panelLocale.value = 'pt_BR';
    dispatch.mockResolvedValue({ template_exists: false });
  });

  it('keeps the text, language and Meta template of a survey already set up, also when saved', async () => {
    dispatch.mockImplementation(async action =>
      action === 'inboxes/getCSATTemplateStatus'
        ? {
            template_exists: true,
            template_name: 'csat_7',
            template_id: 'tpl_1',
            status: 'APPROVED',
            template: { language: 'en' },
          }
        : {}
    );
    const wrapper = mountPage({
      csat_survey_enabled: true,
      csat_config: {
        message: 'How did we do?',
        button_text: 'Please rate us',
        language: 'en',
        template: { name: 'csat_7', language: 'en', status: 'APPROVED' },
      },
    });
    await flushPromises();

    expect(buttonText(wrapper)).toBe('Please rate us');
    expect(templateLanguage(wrapper)).toBe('en');
    expect(wrapper.findComponent(Editor).props('modelValue')).toBe(
      'How did we do?'
    );

    const save = wrapper
      .findAllComponents(NextButton)
      .find(button => button.attributes('type') === 'submit');
    await save.trigger('click');
    await flushPromises();

    const actions = dispatch.mock.calls.map(([action]) => action);
    expect(actions).not.toContain('inboxes/createCSATTemplate');
    const [, payload] = dispatch.mock.calls.find(
      ([action]) => action === 'inboxes/updateInbox'
    );
    expect(payload.csat_config).toMatchObject({
      message: 'How did we do?',
      button_text: 'Please rate us',
      language: 'en',
      template: { name: 'csat_7', language: 'en', status: 'APPROVED' },
    });
  });

  it('keeps the Meta template language when an older survey saved no language', async () => {
    const wrapper = mountPage({
      csat_survey_enabled: true,
      csat_config: {
        button_text: 'Please rate us',
        template: { name: 'csat_7', language: 'en', status: 'APPROVED' },
      },
    });
    await flushPromises();

    expect(templateLanguage(wrapper)).toBe('en');
  });

  it('starts a new survey in the panel language, with a code Meta accepts', async () => {
    const wrapper = mountPage({ csat_survey_enabled: true });
    await flushPromises();

    expect(buttonText(wrapper)).toBe('INBOX_MGMT.CSAT.BUTTON_TEXT.DEFAULT');
    expect(templateLanguage(wrapper)).toBe('pt_BR');
  });

  it('falls back to English when the panel language is not a Meta template code', async () => {
    panelLocale.value = 'pt';
    const wrapper = mountPage({ csat_survey_enabled: true });
    await flushPromises();

    expect(templateLanguage(wrapper)).toBe('en');
  });
});

// Upstream 4.20.3 (#3617): the response window of the survey, on an inbox that is not WhatsApp.
const mountFullPage = (config = {}) =>
  mount(CustomerSatisfactionPage, {
    props: {
      inbox: { id: 1, csat_survey_enabled: true, csat_config: config },
    },
    global: {
      stubs: {
        NextButton: false,
        Editor: true,
        FluentIcon: true,
        FilterSelect: true,
        CSATDisplayTypeSelector: true,
        ConfirmTemplateUpdateDialog: true,
      },
    },
  });

// Fork (#3617): o prazo fica em "Mais opções", fechado por padrão.
const openFullPage = async (config = {}) => {
  const wrapper = mountFullPage(config);
  await wrapper.get('[data-mais-opcoes]').trigger('click');
  return wrapper;
};

const responseWindow = wrapper => wrapper.find('#csat-response-window-days');
const saveButton = wrapper => wrapper.find('button[type="submit"]');

describe('CustomerSatisfactionPage response window', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    whatsApp.value = false;
    dispatch.mockResolvedValue({});
  });

  it('keeps the response window under More options', async () => {
    const wrapper = mountFullPage();
    expect(responseWindow(wrapper).exists()).toBe(false);
    await wrapper.get('[data-mais-opcoes]').trigger('click');
    expect(responseWindow(wrapper).exists()).toBe(true);
  });

  it('defaults existing inboxes to 14 days', async () => {
    expect(responseWindow(await openFullPage()).element.value).toBe('14');
  });

  it('loads the configured response window', async () => {
    const wrapper = await openFullPage({ response_window_days: 3 });
    expect(responseWindow(wrapper).element.value).toBe('3');
  });

  it('saves the response window as a number alongside other CSAT settings', async () => {
    const wrapper = await openFullPage({ message: 'Please rate us' });
    await responseWindow(wrapper).setValue('1');
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith(
      'inboxes/updateInbox',
      expect.objectContaining({
        id: 1,
        csat_config: expect.objectContaining({
          response_window_days: 1,
          message: 'Please rate us',
        }),
      })
    );
  });

  it.each(['', '0', '-1', '1.5'])(
    'prevents saving an invalid response window: %s',
    async value => {
      const wrapper = await openFullPage();
      await responseWindow(wrapper).setValue(value);
      expect(saveButton(wrapper).attributes('disabled')).toBeDefined();
      expect(wrapper.text()).toContain('INBOX_MGMT.CSAT.RESPONSE_WINDOW.ERROR');
      expect(dispatch).not.toHaveBeenCalledWith(
        'inboxes/updateInbox',
        expect.anything()
      );
    }
  );
});
