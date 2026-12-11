import { ref } from 'vue';
import { shallowMount, flushPromises } from '@vue/test-utils';
import CustomerSatisfactionPage from '../CustomerSatisfactionPage.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';
import Editor from 'dashboard/components-next/Editor/Editor.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

// #3669 PR 0: a new survey starts in the panel's language; a survey that is already set up keeps its own text,
// language and Meta template.
const { panelLocale, dispatch } = vi.hoisted(() => ({
  panelLocale: { value: 'pt_BR' },
  dispatch: vi.fn(),
}));

vi.mock('vue-i18n', async importOriginal => ({
  ...(await importOriginal()),
  useI18n: () => ({ t: key => key, locale: ref(panelLocale.value) }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
  useMapGetter: () => ref([]),
}));
vi.mock('dashboard/composables/useInbox', () => ({
  useInbox: () => ({
    isAWhatsAppChannel: ref(true),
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

const buttonText = wrapper => wrapper.findComponent(Input).props('modelValue');
const templateLanguage = wrapper =>
  wrapper.findComponent(ComboBox).props('modelValue');

describe('CustomerSatisfactionPage defaults', () => {
  beforeEach(() => {
    vi.clearAllMocks();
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
