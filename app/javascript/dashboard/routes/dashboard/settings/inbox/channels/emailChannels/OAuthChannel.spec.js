import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import { describe, it, expect, vi } from 'vitest';

// Stub the network/config layer so onMounted resolves to an unconfigured app and
// the credentials form + guide render without hitting real APIs.
vi.mock('dashboard/api/channel/emailOauthApp', () => ({
  default: {
    get: vi.fn(() =>
      Promise.resolve({
        data: {
          configured: false,
          source: null,
          callback_url: 'https://example.test/callback',
          client_id: '',
          tenant_id: '',
        },
      })
    ),
    update: vi.fn(),
  },
}));
vi.mock('dashboard/api/channel/microsoftClient', () => ({
  default: { generateAuthorization: vi.fn() },
}));
vi.mock('dashboard/api/channel/googleClient', () => ({
  default: { generateAuthorization: vi.fn() },
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

import EmailOauthAppAPI from 'dashboard/api/channel/emailOauthApp';
import MicrosoftClient from 'dashboard/api/channel/microsoftClient';
import { useAlert } from 'dashboard/composables';
import OAuthChannel from './OAuthChannel.vue';
import { withFullI18n } from 'test-i18n';

// The global setup registers an empty i18n instance; this spec asserts on
// translated guide copy, so load the real messages (see vitest.setup.js).
withFullI18n();

const stubs = { SettingsSubPageHeader: true, NextButton: true };

const mountChannel = provider =>
  mount(OAuthChannel, {
    props: {
      provider,
      title: 'Connect',
      description: 'desc',
      submitButtonText: 'Sign in',
      errorMessage: 'error',
    },
    global: { stubs },
  });

describe('OAuthChannel onboarding redesign', () => {
  it('renders a form-narrow, guide-dominant layout (not the old 3-col grid)', async () => {
    const wrapper = mountChannel('microsoft');
    await flushPromises();

    // The rejected layout used lg:grid-cols-3 with the form at col-span-2 (form-dominant).
    expect(wrapper.html()).not.toContain('lg:grid-cols-3');
    // Form is a fixed narrow column; the guide takes the remaining width.
    expect(wrapper.html()).toContain('lg:w-[340px]');
    const aside = wrapper.find('aside');
    expect(aside.exists()).toBe(true);
    expect(aside.classes()).toContain('lg:flex-1');
  });

  it('keeps the credentials form alongside the guide', async () => {
    const wrapper = mountChannel('microsoft');
    await flushPromises();

    expect(wrapper.find('form').exists()).toBe(true);
    expect(wrapper.find('aside').exists()).toBe(true);
  });

  it('surfaces calendar as a required capability and setup step', async () => {
    const wrapper = mountChannel('microsoft');
    await flushPromises();

    const guide = wrapper.find('aside').text();
    expect(guide).toContain('Calendar');
    // GUIDE_BADGE_REQUIRED (capability) + GUIDE_BADGE_MANDATORY (setup step).
    expect(guide).toContain('Required');
    expect(guide).toContain('Mandatory');
  });

  it('includes clickable documentation links in the guide', async () => {
    const wrapper = mountChannel('microsoft');
    await flushPromises();

    const links = wrapper.find('aside').findAll('a[target="_blank"]');
    // App registration link + calendar setup link.
    expect(links.length).toBeGreaterThanOrEqual(2);
    const hrefs = links.map(a => a.attributes('href'));
    expect(hrefs.some(h => h.includes('portal.azure.com'))).toBe(true);
    expect(hrefs.some(h => h.includes('learn.microsoft.com'))).toBe(true);
  });

  it('adapts send capability and app link for the microsoft provider', async () => {
    const wrapper = mountChannel('microsoft');
    await flushPromises();

    const aside = wrapper.find('aside');
    expect(aside.text()).toContain('Microsoft Graph');
    expect(aside.text()).not.toContain('Gmail');
    expect(aside.html()).toContain('portal.azure.com');
  });

  it('adapts send capability and app link for the google provider', async () => {
    const wrapper = mountChannel('google');
    await flushPromises();

    const aside = wrapper.find('aside');
    expect(aside.text()).toContain('Gmail');
    expect(aside.text()).not.toContain('Microsoft Graph');
    expect(aside.html()).toContain('console.cloud.google.com');
  });

  it('tells google users to enable the Gmail API, not just the Calendar API', async () => {
    const wrapper = mountChannel('google');
    await flushPromises();

    // The mailbox path is IMAP/SMTP (mail.google.com scope), which lives under the
    // Gmail API — enabling only the Calendar API would leave the inbox unauthorized.
    const guide = wrapper.find('aside').text();
    expect(guide).toContain('Gmail API');
    expect(guide).toContain('Google Calendar API');
  });

  it('renders the callback url as a read-only field that does not wrap mid-word', async () => {
    const wrapper = mountChannel('microsoft');
    await flushPromises();

    const callback = wrapper.find('input[readonly]');
    expect(callback.exists()).toBe(true);
    expect(callback.element.value).toBe('https://example.test/callback');
    // truncate (single line + ellipsis) replaces the old break-all wrapping.
    expect(callback.classes()).toContain('truncate');
    expect(wrapper.html()).not.toContain('break-all');
  });

  it('renders only the authorize form (not credentials) when already configured', async () => {
    EmailOauthAppAPI.get.mockResolvedValueOnce({
      data: {
        configured: true,
        source: 'account',
        callback_url: 'https://example.test/callback',
        client_id: 'abc',
        tenant_id: '',
      },
    });

    const wrapper = mountChannel('microsoft');
    await flushPromises();

    // Mutual exclusivity: exactly one form, and the credentials inputs are gone.
    expect(wrapper.findAll('form')).toHaveLength(1);
    expect(wrapper.find('input').exists()).toBe(false);
    // Guide stays visible in the authorize state too.
    expect(wrapper.find('aside').exists()).toBe(true);
  });
});

// D11 (#3793): a validade do segredo da Microsoft vai junto com a chave, para o lembrete de 30 e 7 dias.
describe('OAuthChannel secret expiry', () => {
  const ChoiceSelectStub = {
    name: 'ChoiceSelect',
    props: ['modelValue', 'options', 'invalid'],
    emits: ['update:modelValue'],
    template: '<div class="choice-select-stub" />',
  };

  const montarComEscolha = provider =>
    mount(OAuthChannel, {
      props: {
        provider,
        title: 'Connect',
        description: 'desc',
        submitButtonText: 'Sign in',
        errorMessage: 'error',
      },
      global: {
        stubs: { ...stubs, ChoiceSelect: ChoiceSelectStub, RouterLink: true },
        plugins: [
          createStore({
            getters: {
              'agents/getAgents': () => [
                { role: 'administrator', name: 'Ana Admin' },
              ],
            },
            actions: { 'agents/get': () => {} },
          }),
        ],
      },
    });

  const preencher = async wrapper => {
    const [id, segredo] = wrapper.findAll('input:not([readonly])');
    await id.setValue('abc');
    await segredo.setValue('s3gr3d0');
  };

  it('asks how long the Microsoft secret lasts before saving and sends the expiry date', async () => {
    EmailOauthAppAPI.update.mockClear();
    EmailOauthAppAPI.update.mockResolvedValueOnce({});
    const wrapper = montarComEscolha('microsoft');
    await flushPromises();
    await preencher(wrapper);

    await wrapper.find('form').trigger('submit');
    expect(EmailOauthAppAPI.update).not.toHaveBeenCalled();

    const escolha = wrapper.findComponent(ChoiceSelectStub);
    expect(escolha.props('options').map(o => o.value)).toEqual([
      '6',
      '12',
      '18',
      '24',
      '3',
      'nao_sei',
    ]);
    expect(wrapper.text()).toContain('Just choose when the secret expires.');
    expect(escolha.props('invalid')).toBe(false);
    await escolha.element.parentElement.dispatchEvent(
      new FocusEvent('focusout', { bubbles: true })
    );
    await wrapper.vm.$nextTick();
    expect(escolha.props('invalid')).toBe(true);
    await escolha.vm.$emit('update:modelValue', '24');
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    // Dia 1º: somar meses a partir do dia 31 pularia para o mês seguinte.
    const esperado = new Date();
    esperado.setDate(1);
    esperado.setMonth(esperado.getMonth() + 24);
    const [, dados] = EmailOauthAppAPI.update.mock.calls[0];
    expect(dados.segredoVenceEstimado).toBe(false);
    expect(wrapper.text()).toContain('Secret saved. It expires on');
    expect(dados.segredoVenceEm).toMatch(/^\d{4}-\d{2}-\d{2}$/);
    expect(dados.segredoVenceEm.slice(0, 7)).toBe(
      `${esperado.getFullYear()}-${String(esperado.getMonth() + 1).padStart(2, '0')}`
    );
  });

  it('saves an estimated 6-month date when the person does not know', async () => {
    EmailOauthAppAPI.update.mockClear();
    EmailOauthAppAPI.update.mockResolvedValueOnce({});
    const wrapper = montarComEscolha('microsoft');
    await flushPromises();
    await preencher(wrapper);

    await wrapper
      .findComponent(ChoiceSelectStub)
      .vm.$emit('update:modelValue', 'nao_sei');
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    // Dia 1º: somar meses a partir do dia 31 pularia para o mês seguinte.
    const esperado = new Date();
    esperado.setDate(1);
    esperado.setMonth(esperado.getMonth() + 6);
    const [, dados] = EmailOauthAppAPI.update.mock.calls[0];
    expect(dados.segredoVenceEstimado).toBe(true);
    expect(dados.segredoVenceEm.slice(0, 7)).toBe(
      `${esperado.getFullYear()}-${String(esperado.getMonth() + 1).padStart(2, '0')}`
    );
  });

  it('does not ask for an expiry for Google', async () => {
    EmailOauthAppAPI.update.mockClear();
    EmailOauthAppAPI.update.mockResolvedValueOnce({});
    const wrapper = montarComEscolha('google');
    await flushPromises();
    await preencher(wrapper);

    expect(wrapper.findComponent(ChoiceSelectStub).exists()).toBe(false);
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(EmailOauthAppAPI.update.mock.calls[0][1].segredoVenceEm).toBe(
      undefined
    );
  });

  it('tells who to ask when the person cannot manage integrations', async () => {
    EmailOauthAppAPI.get.mockRejectedValueOnce({ response: { status: 403 } });
    const wrapper = montarComEscolha('microsoft');
    await flushPromises();

    expect(wrapper.text()).toContain(
      'Only whoever manages the account integrations adds or changes'
    );
    expect(wrapper.text()).toContain(
      'Ask Ana Admin: they open this same screen'
    );
    expect(wrapper.findComponent(ChoiceSelectStub).exists()).toBe(false);
  });

  it('says who to ask, on the screen, when the secret is missing and the person cannot add it', async () => {
    EmailOauthAppAPI.get.mockRejectedValueOnce({ response: { status: 403 } });
    MicrosoftClient.generateAuthorization.mockRejectedValueOnce({
      response: { status: 422, data: { error: 'sem_chave_da_conta' } },
    });
    const wrapper = montarComEscolha('microsoft');
    await flushPromises();
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toContain(
      'The secret from Microsoft is still missing. Ask Ana Admin.'
    );
  });

  it('swaps the missing-secret note for the generic error when a later try fails for another reason', async () => {
    useAlert.mockClear();
    EmailOauthAppAPI.get.mockRejectedValueOnce({ response: { status: 403 } });
    MicrosoftClient.generateAuthorization
      .mockRejectedValueOnce({
        response: { status: 422, data: { error: 'sem_chave_da_conta' } },
      })
      .mockRejectedValueOnce({ response: { status: 500 } });
    const wrapper = montarComEscolha('microsoft');
    await flushPromises();
    await wrapper.find('form').trigger('submit');
    await flushPromises();
    expect(wrapper.find('[role="alert"]').exists()).toBe(true);
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    expect(useAlert).toHaveBeenCalled();
  });
});
