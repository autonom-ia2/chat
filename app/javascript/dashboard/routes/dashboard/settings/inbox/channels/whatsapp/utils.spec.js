import {
  EMBEDDED_SIGNUP_VERSION,
  SIGNUP_RESULT,
  classifySignupEvent,
  initWhatsAppEmbeddedSignup,
  isValidBusinessData,
} from './utils';

// #3684: Embedded Signup v2/v3 were retired on 15/10/2026. The popup asks for v4 explicitly
// and no longer sends the ignored `sessionInfoVersion`; the v4 payloads below are the ones
// Meta documents for the session logging message event.
describe('initWhatsAppEmbeddedSignup', () => {
  afterEach(() => {
    delete window.FB;
  });

  const abrir = resposta => {
    window.FB = { login: vi.fn(callback => callback(resposta)) };
    return initWhatsAppEmbeddedSignup('config-id');
  };

  it('pins v4 and keeps coexistence, without sessionInfoVersion', async () => {
    await abrir({ authResponse: { code: 'auth-code' } });

    const [, opcoes] = window.FB.login.mock.calls[0];
    expect(EMBEDDED_SIGNUP_VERSION).toBe('v4');
    expect(opcoes).toEqual({
      config_id: 'config-id',
      response_type: 'code',
      override_default_response_type: true,
      extras: {
        setup: {},
        featureType: 'whatsapp_business_app_onboarding',
        version: 'v4',
      },
    });
    expect(opcoes.extras).not.toHaveProperty('sessionInfoVersion');
  });

  it('resolves with the code', async () => {
    await expect(abrir({ authResponse: { code: 'auth-code' } })).resolves.toBe(
      'auth-code'
    );
  });

  it('rejects when the person closes the popup', async () => {
    await expect(abrir({ authResponse: null })).rejects.toThrow(
      'Login cancelled'
    );
  });
});

describe('v4 session logging payloads', () => {
  it('FINISH (Cloud API) is a completion', () => {
    const data = {
      type: 'WA_EMBEDDED_SIGNUP',
      event: 'FINISH',
      data: { phone_number_id: '1', waba_id: '2', business_id: '3' },
    };

    expect(classifySignupEvent(data)).toEqual({
      type: SIGNUP_RESULT.FINISH,
      isCoexistence: false,
    });
    expect(isValidBusinessData(data.data)).toBe(true);
  });

  it('coexistence FINISH carries only waba_id and is still valid', () => {
    const data = {
      type: 'WA_EMBEDDED_SIGNUP',
      event: 'FINISH_WHATSAPP_BUSINESS_APP_ONBOARDING',
      data: { waba_id: '2' },
    };

    expect(classifySignupEvent(data)).toEqual({
      type: SIGNUP_RESULT.FINISH,
      isCoexistence: true,
    });
    expect(isValidBusinessData(data.data)).toBe(true);
  });

  it('CANCEL with only current_step is a plain cancel', () => {
    expect(
      classifySignupEvent({
        type: 'WA_EMBEDDED_SIGNUP',
        event: 'CANCEL',
        data: { current_step: 'PHONE_NUMBER_SETUP' },
      })
    ).toEqual({ type: SIGNUP_RESULT.CANCEL });
  });

  it('ERROR keeps the reason Meta sent', () => {
    expect(
      classifySignupEvent({
        type: 'WA_EMBEDDED_SIGNUP',
        event: 'ERROR',
        data: {
          error_message: 'Número já usado',
          error_code: '524126',
          session_id: 's',
          timestamp: '1765500000000',
        },
      })
    ).toEqual({ type: SIGNUP_RESULT.ERROR, errorMessage: 'Número já usado' });
  });
});
