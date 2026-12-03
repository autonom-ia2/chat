import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { flushPromises, mount } from '@vue/test-utils';
import AcceptInvitation from '../Index.vue';
import store from 'v3/store';

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

// The store reads window.globalConfig on import, with the names the server page uses.
vi.hoisted(() => {
  window.globalConfig = {
    INSTALLATION_NAME: 'Chat2You',
    LOGO: 'https://cdn.example.com/logo.png',
    LOGO_DARK: 'https://cdn.example.com/logo-dark.png',
  };
});

const VALID_PASSWORD = 'Senha!1234';

const reply = (status, body) => ({
  ok: status < 400,
  status,
  json: () => Promise.resolve(body),
});

const EMAIL_PROOF_URL =
  'https://auth.api-autonomia.com/auth/product-invitations/email-proof';

describe('Accept invitation page', () => {
  let originalLocation;
  let assign;
  let emailProofAnswers;
  let emailProofCalls;

  // The e-mail route answers apart, so the other calls keep the order the page makes them.
  const otherCalls = vi.fn();

  beforeEach(() => {
    originalLocation = window.location;
    assign = vi.fn();
    delete window.location;
    window.location = { origin: 'https://chat.example.com', assign };
    window.chatwootConfig = { autonomiaSsoUrl: '/auth/autonomia' };
    otherCalls.mockReset();
    emailProofCalls = [];
    // By default, the check cannot be reached and the page goes on without it.
    emailProofAnswers = {};
    global.fetch = vi.fn((url, options) => {
      if (url !== EMAIL_PROOF_URL) return otherCalls(url, options);
      const body = JSON.parse(options.body);
      emailProofCalls.push(body);
      const answer = emailProofAnswers[body.action];
      if (!answer) return Promise.reject(new TypeError('Failed to fetch'));
      return Promise.resolve(typeof answer === 'function' ? answer() : answer);
    });
  });

  afterEach(() => {
    window.location = originalLocation;
    vi.restoreAllMocks();
  });

  const mountPage = async (props = { token: 'abc' }) => {
    const wrapper = mount(AcceptInvitation, {
      props,
      global: {
        plugins: [store],
        stubs: { 'fluent-icon': true },
      },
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
      otherCalls.mockResolvedValue(reply(status, { valid: false, reason }));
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

  it.each([
    ['valid', reply(200, { valid: true })],
    ['refused', reply(404, { valid: false, reason: 'invalid' })],
  ])('shows the brand logo on a %s invitation', async (_, response) => {
    otherCalls.mockResolvedValue(response);
    const wrapper = await mountPage();

    expect(
      wrapper
        .findAll('img')
        .map(({ element }) => [element.getAttribute('src'), element.alt])
    ).toEqual([
      ['https://cdn.example.com/logo.png', 'Chat2You'],
      ['https://cdn.example.com/logo-dark.png', 'Chat2You'],
    ]);
  });

  it('explains what to do when the link has no token', async () => {
    const wrapper = await mountPage({ token: '' });

    expect(help(wrapper).exists()).toBe(true);
    expect(fetch).not.toHaveBeenCalled();
  });

  it.each([
    ['network failure', () => Promise.reject(new Error('offline'))],
    ['server failure', () => Promise.resolve(reply(502, {}))],
  ])('keeps the form open on %s', async (_, response) => {
    otherCalls.mockImplementation(response);
    const wrapper = await mountPage();

    expect(wrapper.find('form').exists()).toBe(true);
    expect(help(wrapper).exists()).toBe(false);
  });

  it('accepts a valid invitation and goes to the login', async () => {
    otherCalls
      .mockResolvedValueOnce(reply(200, { valid: true }))
      .mockResolvedValueOnce(
        reply(201, {
          loginUrl: 'https://chat.example.com/login?client_id=chat2you',
        })
      );
    const wrapper = await mountPage();
    await submitPassword(wrapper);

    const [url, options] = otherCalls.mock.calls[1];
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
    otherCalls
      .mockResolvedValueOnce(reply(200, { valid: true }))
      .mockResolvedValueOnce(reply(404, { error: { code, message: 'x' } }));
    const wrapper = await mountPage();
    await submitPassword(wrapper);

    expect(help(wrapper).text()).toContain(title);
    expect(assign).not.toHaveBeenCalled();
  });

  it('keeps the form open on any other refusal from the Auth', async () => {
    otherCalls
      .mockResolvedValueOnce(reply(200, { valid: true }))
      .mockResolvedValueOnce(
        reply(400, { error: { code: 'VALIDATION_ERROR', message: 'x' } })
      );
    const wrapper = await mountPage();
    await submitPassword(wrapper);

    expect(wrapper.find('form').exists()).toBe(true);
    expect(help(wrapper).exists()).toBe(false);
  });

  describe('when the e-mail check answers', () => {
    const EMAIL = 'an•••@example.com';
    const check = (values = {}) =>
      reply(200, {
        email: EMAIL,
        existingLogin: false,
        emailProofRequired: true,
        codePending: false,
        resendInSeconds: 0,
        ...values,
      });
    const refusal = (status, code) =>
      reply(status, { error: { code, message: 'x' } });

    const step = (wrapper, name) =>
      wrapper.find(`[data-testid="email_code_${name}"]`);
    const click = async (wrapper, testId) => {
      await wrapper.find(`[data-testid="${testId}"]`).trigger('click');
      await flushPromises();
    };
    const typeCode = async (wrapper, code) => {
      await wrapper.find('input[name="email_code"]').setValue(code);
      await wrapper.find('form').trigger('submit');
      await flushPromises();
    };

    beforeEach(() => {
      otherCalls.mockResolvedValueOnce(reply(200, { valid: true }));
      emailProofAnswers = {
        check: check(),
        send: reply(200, { email: EMAIL, resendInSeconds: 30 }),
        verify: reply(200, { emailProof: 'proof-from-code' }),
      };
    });

    afterEach(() => vi.useRealTimers());

    it('goes straight to the password with the link of the e-mail', async () => {
      emailProofAnswers.check = check({ emailProofRequired: false });
      otherCalls.mockResolvedValueOnce(reply(201, {}));
      const wrapper = await mountPage({
        token: 'abc',
        invitationProof: 'proof-from-email',
      });
      expect(emailProofCalls).toEqual([
        { action: 'check', token: 'abc', emailProof: 'proof-from-email' },
      ]);

      await submitPassword(wrapper);
      expect(JSON.parse(otherCalls.mock.calls[1][1].body)).toMatchObject({
        token: 'abc',
        emailProof: 'proof-from-email',
      });
      expect(assign).toHaveBeenCalledTimes(1);
    });

    it('asks for the code before the password with a shared link', async () => {
      otherCalls.mockResolvedValueOnce(reply(201, {}));
      const wrapper = await mountPage();
      expect(step(wrapper, 'ask').exists()).toBe(true);
      expect(wrapper.find('input').exists()).toBe(false);
      expect(emailProofCalls).toHaveLength(1);

      await click(wrapper, 'email_code_send');
      expect(step(wrapper, 'code').exists()).toBe(true);

      await typeCode(wrapper, '418 205');
      expect(emailProofCalls.at(-1)).toEqual({
        action: 'verify',
        token: 'abc',
        code: '418205',
      });

      await submitPassword(wrapper);
      expect(JSON.parse(otherCalls.mock.calls[1][1].body)).toMatchObject({
        emailProof: 'proof-from-code',
      });
      expect(assign).toHaveBeenCalledTimes(1);
    });

    it('goes back to the code when the person reopens the link', async () => {
      emailProofAnswers.check = check({ codePending: true });
      const wrapper = await mountPage();
      expect(step(wrapper, 'code').exists()).toBe(true);
      expect(emailProofCalls.map(({ action }) => action)).toEqual(['check']);
    });

    it('only continues with the six numbers', async () => {
      emailProofAnswers.check = check({ codePending: true });
      const wrapper = await mountPage();
      const input = wrapper.find('input[name="email_code"]');
      const button = wrapper.find('[data-testid="email_code_verify"]');

      await input.setValue('12a3');
      expect(input.element.value).toBe('123');
      await input.setValue('123a');
      expect(input.element.value).toBe('123');
      expect(button.attributes('disabled')).toBeDefined();
      await wrapper.find('form').trigger('submit');
      expect(emailProofCalls).toHaveLength(1);

      await input.setValue('1234567');
      expect(input.element.value).toBe('123456');
      await input.setValue('12345678');
      expect(input.element.value).toBe('123456');
      expect(button.attributes('disabled')).toBeUndefined();
    });

    it('lets the person fix a wrong code', async () => {
      emailProofAnswers.check = check({ codePending: true });
      emailProofAnswers.verify = refusal(400, 'EMAIL_CODE_INVALID');
      const wrapper = await mountPage();
      await typeCode(wrapper, '000000');
      expect(wrapper.find('[role="alert"]').text()).toBe(
        'ACCEPT_INVITATION.EMAIL_CODE.WRONG'
      );

      emailProofAnswers.verify = reply(200, { emailProof: 'proof' });
      await typeCode(wrapper, '418205');
      expect(wrapper.findAll('input[type="password"]')).toHaveLength(2);
    });

    it.each([
      [410, 'EMAIL_CODE_EXPIRED', 'expired'],
      [429, 'EMAIL_CODE_ATTEMPTS', 'attempts'],
    ])('offers another code on %s %s', async (status, code, name) => {
      emailProofAnswers.check = check({ codePending: true });
      emailProofAnswers.verify = refusal(status, code);
      const wrapper = await mountPage();
      await typeCode(wrapper, '000000');
      expect(step(wrapper, name).exists()).toBe(true);

      await click(wrapper, 'email_code_send');
      expect(step(wrapper, 'code').text()).toContain(
        'ACCEPT_INVITATION.EMAIL_CODE.CODE.SENT_AGAIN.WITH_EMAIL'
      );
      expect(wrapper.find('input').element.value).toBe('');
    });

    it('opens the code when the answer of the sending got lost', async () => {
      emailProofAnswers.send = () => Promise.reject(new Error('offline'));
      const answers = [check(), check({ codePending: true })];
      emailProofAnswers.check = () => answers.shift();
      const wrapper = await mountPage();
      await click(wrapper, 'email_code_send');
      expect(step(wrapper, 'code').exists()).toBe(true);
    });

    it('does not send another code while one is being checked', async () => {
      emailProofAnswers.check = check({ codePending: true });
      emailProofAnswers.verify = () => new Promise(() => {});
      const wrapper = await mountPage();
      await typeCode(wrapper, '418205');
      await click(wrapper, 'email_code_resend');
      expect(emailProofCalls.map(({ action }) => action)).toEqual([
        'check',
        'verify',
      ]);
    });

    it('takes the focus to the title of the next step', async () => {
      emailProofAnswers.check = check({ codePending: true });
      const wrapper = mount(AcceptInvitation, {
        props: { token: 'abc' },
        attachTo: document.body,
        global: { plugins: [store], stubs: { 'fluent-icon': true } },
      });
      await flushPromises();
      expect(document.activeElement.name).toBe('email_code');

      await typeCode(wrapper, '418205');
      expect(document.activeElement.tagName).toBe('H1');
      expect(document.activeElement.textContent).toContain(
        'ACCEPT_INVITATION.TITLE'
      );
      wrapper.unmount();
    });

    it('waits before another code', async () => {
      vi.useFakeTimers();
      const wrapper = mount(AcceptInvitation, {
        props: { token: 'abc' },
        global: {
          plugins: [store],
          stubs: { 'fluent-icon': true },
        },
      });
      await vi.advanceTimersByTimeAsync(0);
      await wrapper.find('[data-testid="email_code_send"]').trigger('click');
      await vi.advanceTimersByTimeAsync(1);
      const resend = () => wrapper.find('[data-testid="email_code_resend"]');
      expect(resend().attributes('disabled')).toBeDefined();
      expect(resend().attributes('label')).toContain('RESEND_IN');

      await vi.advanceTimersByTimeAsync(31000);
      expect(resend().attributes('disabled')).toBeUndefined();
      wrapper.unmount();
    });

    it.each([
      ['SEND_ERROR', () => refusal(503, 'EMAIL_CODE_NOT_SENT')],
      ['SEND_ERROR', () => Promise.reject(new Error('offline'))],
      ['LIMIT', () => refusal(429, 'EMAIL_CODE_LIMIT')],
    ])('says when the code was not sent (%s)', async (message, answer) => {
      emailProofAnswers.send = answer;
      const wrapper = await mountPage();
      await click(wrapper, 'email_code_send');

      expect(step(wrapper, 'ask').exists()).toBe(true);
      expect(wrapper.find('[data-testid="email_code_send_error"]').text()).toBe(
        `ACCEPT_INVITATION.EMAIL_CODE.${message}`
      );
    });

    it('sends whoever already has an account to the login', async () => {
      emailProofAnswers.check = check({ existingLogin: true });
      const wrapper = await mountPage();
      expect(wrapper.find('[data-testid="existing_login"]').exists()).toBe(
        true
      );
      expect(wrapper.find('input').exists()).toBe(false);

      await click(wrapper, 'existing_login_sign_in');
      expect(assign).toHaveBeenCalledWith(
        'https://chat.example.com/auth/autonomia?prompt=login'
      );
    });

    it('does the same when the account shows up while sending the code', async () => {
      emailProofAnswers.send = refusal(409, 'EXISTING_USER_LOGIN_REQUIRED');
      const wrapper = await mountPage();
      await click(wrapper, 'email_code_send');
      expect(wrapper.find('[data-testid="existing_login"]').exists()).toBe(
        true
      );
    });

    it.each([
      [404, 'INVITATION_NOT_FOUND', 'INVALID_LINK'],
      [410, 'INVITATION_EXPIRED', 'EXPIRED'],
    ])(
      'shows the help when the check answers %s %s',
      async (status, code, title) => {
        emailProofAnswers.check = refusal(status, code);
        const wrapper = await mountPage();
        expect(help(wrapper).text()).toContain(
          `ACCEPT_INVITATION.ERRORS.${title}`
        );
      }
    );

    it('asks for the code when the password is refused without proof', async () => {
      emailProofAnswers.check = reply(503, {});
      otherCalls.mockResolvedValueOnce(refusal(403, 'EMAIL_PROOF_REQUIRED'));
      const wrapper = await mountPage();
      await submitPassword(wrapper);

      expect(step(wrapper, 'ask').exists()).toBe(true);
      expect(step(wrapper, 'ask').text()).toContain('WITHOUT_EMAIL');
      expect(assign).not.toHaveBeenCalled();
    });
  });

  it('sends whoever already has an account to the login when only the password step finds out', async () => {
    otherCalls
      .mockResolvedValueOnce(reply(200, { valid: true }))
      .mockResolvedValueOnce(
        reply(409, {
          error: { code: 'EXISTING_USER_LOGIN_REQUIRED', message: 'x' },
        })
      );
    const wrapper = await mountPage();
    await submitPassword(wrapper);

    expect(wrapper.find('[data-testid="existing_login"]').text()).toContain(
      'ACCEPT_INVITATION.EXISTING_LOGIN.DESCRIPTION.WITHOUT_EMAIL'
    );
  });

  it('does not hold the person when nobody answers', async () => {
    vi.useFakeTimers();
    fetch.mockImplementation(
      (_, options) =>
        new Promise((resolve, reject) => {
          options.signal.addEventListener('abort', () =>
            reject(new Error('aborted'))
          );
        })
    );
    const wrapper = mount(AcceptInvitation, {
      props: { token: 'abc' },
      global: { plugins: [store], stubs: { 'fluent-icon': true } },
    });
    await vi.advanceTimersByTimeAsync(0);
    expect(wrapper.find('[data-testid="invitation_loading"]').exists()).toBe(
      true
    );

    await vi.advanceTimersByTimeAsync(8000);
    expect(wrapper.find('form').exists()).toBe(true);
    vi.useRealTimers();
  });
});
