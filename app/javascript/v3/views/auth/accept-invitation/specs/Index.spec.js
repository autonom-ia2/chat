import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { flushPromises, mount } from '@vue/test-utils';
import AcceptInvitation from '../Index.vue';

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const VALID_PASSWORD = 'Senha!1234';

const reply = (status, body) => ({
  ok: status < 400,
  status,
  json: () => Promise.resolve(body),
});

describe('Accept invitation page', () => {
  let originalLocation;
  let assign;

  beforeEach(() => {
    originalLocation = window.location;
    assign = vi.fn();
    delete window.location;
    window.location = { origin: 'https://chat.example.com', assign };
    window.chatwootConfig = { autonomiaSsoUrl: '/auth/autonomia' };
    window.globalConfig = {};
    global.fetch = vi.fn();
  });

  afterEach(() => {
    window.location = originalLocation;
    vi.restoreAllMocks();
  });

  const mountPage = async (props = { token: 'abc', clientId: 'chat2you' }) => {
    const wrapper = mount(AcceptInvitation, {
      props,
      global: { mocks: { $t: key => key }, stubs: { 'fluent-icon': true } },
    });
    await flushPromises();
    return wrapper;
  };

  const submitPassword = async wrapper => {
    const [password, confirmation] = wrapper.findAll('input');
    await password.setValue(VALID_PASSWORD);
    await confirmation.setValue(VALID_PASSWORD);
    await wrapper.find('form').trigger('submit');
    await flushPromises();
  };

  const help = wrapper => wrapper.find('[data-testid="invalid_invitation"]');

  it.each([
    [404, 'invalid', 'ACCEPT_INVITATION.ERRORS.INVALID_LINK', 'HAS_PASSWORD'],
    [410, 'expired', 'ACCEPT_INVITATION.ERRORS.EXPIRED', 'NO_ACCESS'],
  ])(
    'explains what to do when the chat refuses the link (%s %s)',
    async (status, reason, title, firstHelp) => {
      fetch.mockResolvedValue(reply(status, { valid: false, reason }));
      const wrapper = await mountPage();

      expect(help(wrapper).text()).toContain(title);
      expect(help(wrapper).findAll('p')[0].text()).toBe(
        `ACCEPT_INVITATION.HELP.${firstHelp}`
      );
      expect(wrapper.find('form').exists()).toBe(false);

      await wrapper
        .find('[data-testid="invalid_invitation_sign_in"]')
        .trigger('click');
      expect(assign).toHaveBeenCalledWith(
        'https://chat.example.com/auth/autonomia?prompt=login'
      );
    }
  );

  it('explains what to do when the link has no token', async () => {
    const wrapper = await mountPage({ token: '', clientId: '' });

    expect(help(wrapper).exists()).toBe(true);
    expect(fetch).not.toHaveBeenCalled();
  });

  it.each([
    ['network failure', () => Promise.reject(new Error('offline'))],
    ['server failure', () => Promise.resolve(reply(502, {}))],
  ])('keeps the form open on %s', async (_, response) => {
    fetch.mockImplementation(response);
    const wrapper = await mountPage();

    expect(wrapper.find('form').exists()).toBe(true);
    expect(help(wrapper).exists()).toBe(false);
  });

  it('accepts a valid invitation and goes to the login', async () => {
    fetch
      .mockResolvedValueOnce(reply(200, { valid: true }))
      .mockResolvedValueOnce(
        reply(201, {
          loginUrl: 'https://chat.example.com/login?client_id=chat2you',
        })
      );
    const wrapper = await mountPage();
    await submitPassword(wrapper);

    const [url, options] = fetch.mock.calls[1];
    expect(url).toBe(
      'https://auth.api-autonomia.com/auth/product-invitations/accept'
    );
    expect(JSON.parse(options.body)).toEqual({
      token: 'abc',
      password: VALID_PASSWORD,
      confirmPassword: VALID_PASSWORD,
    });
    expect(assign).toHaveBeenCalledWith(
      'https://chat.example.com/auth/autonomia?prompt=login'
    );
  });

  it.each([
    ['INVITATION_NOT_FOUND', 'ACCEPT_INVITATION.ERRORS.INVALID_LINK'],
    ['INVITATION_EXPIRED', 'ACCEPT_INVITATION.ERRORS.EXPIRED'],
  ])('shows the help when the Auth answers %s', async (code, title) => {
    fetch
      .mockResolvedValueOnce(reply(200, { valid: true }))
      .mockResolvedValueOnce(reply(404, { error: { code, message: 'x' } }));
    const wrapper = await mountPage();
    await submitPassword(wrapper);

    expect(help(wrapper).text()).toContain(title);
    expect(assign).not.toHaveBeenCalled();
  });

  it('keeps the form open on any other refusal from the Auth', async () => {
    fetch
      .mockResolvedValueOnce(reply(200, { valid: true }))
      .mockResolvedValueOnce(
        reply(400, { error: { code: 'VALIDATION_ERROR', message: 'x' } })
      );
    const wrapper = await mountPage();
    await submitPassword(wrapper);

    expect(wrapper.find('form').exists()).toBe(true);
    expect(help(wrapper).exists()).toBe(false);
  });
});
