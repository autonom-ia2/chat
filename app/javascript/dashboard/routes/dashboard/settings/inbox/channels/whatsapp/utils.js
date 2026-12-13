import { loadScript } from 'dashboard/helper/DOMHelpers';

export const loadFacebookSdk = async () => {
  return loadScript('https://connect.facebook.net/en_US/sdk.js', {
    async: true,
    defer: true,
    crossOrigin: 'anonymous',
  });
};

export const initializeFacebook = (appId, apiVersion) => {
  const version = apiVersion || 'v22.0';
  return new Promise(resolve => {
    const init = () => {
      window.FB.init({
        appId,
        autoLogAppEvents: true,
        xfbml: true,
        version,
      });
      resolve();
    };

    if (window.FB) {
      init();
    } else {
      window.fbAsyncInit = init;
    }
  });
};

// #3829: the WABA (Meta's "messaging account") the signup shared with us. v4 sends it as
// `waba_id`; v5 renames it to `messaging_account_ids`, an array. Both are read so the switch
// to v5 is only EMBEDDED_SIGNUP_VERSION. Meta does not say when v5 lists more than one, and
// picking one could connect the wrong account, so several IDs count as none (the backend's
// Whatsapp::EmbeddedSignupService.waba_id_from applies the same rule).
export const wabaIdFrom = businessData => {
  if (!businessData) return '';
  const { waba_id: wabaId, messaging_account_ids: accountIds } = businessData;
  if (wabaId) return wabaId;
  if (Array.isArray(accountIds) && accountIds.length === 1) {
    return accountIds[0] || '';
  }
  return '';
};

// Only the WABA ID is guaranteed: Meta's coexistence FINISH_WHATSAPP_BUSINESS_APP_ONBOARDING
// event documents data: { waba_id } alone — no business_id or phone_number_id.
// FINISH_ONLY_WABA also arrives without a phone number, and `business_id` is absent
// in some Coexistence payloads — requiring either of them rejected valid signups.
export const isValidBusinessData = businessData =>
  Boolean(wabaIdFrom(businessData));

const COEXISTENCE_FINISH_EVENT = 'FINISH_WHATSAPP_BUSINESS_APP_ONBOARDING';

const FINISH_EVENTS = ['FINISH', COEXISTENCE_FINISH_EVENT];

// Terminal events that end the flow without a Cloud API phone number we can build an
// inbox from. Embedded Signup v4 can emit any of them depending on the products
// enabled on the configuration; without an explicit branch the popup simply closes
// and the caller waits on a promise that never settles.
const UNSUPPORTED_FINISH_EVENTS = [
  'FINISH_ONLY_WABA',
  'FINISH_OBO_MIGRATION',
  'FINISH_GRANT_ONLY_API_ACCESS',
];

export const SIGNUP_RESULT = Object.freeze({
  FINISH: 'finish',
  UNSUPPORTED: 'unsupported',
  CANCEL: 'cancel',
  ERROR: 'error',
  IGNORE: 'ignore',
});

// Completions the fork sends to the backend (#225). UNSUPPORTED ones
// (FINISH_ONLY_WABA, FINISH_OBO_MIGRATION, FINISH_GRANT_ONLY_API_ACCESS) are
// not refused here: Whatsapp::PhoneInfoService resolves the WABA's only number
// (or the reauthorized channel's own number) and fails with a clear error when
// that is ambiguous.
export const COMPLETION_RESULTS = Object.freeze([
  SIGNUP_RESULT.FINISH,
  SIGNUP_RESULT.UNSUPPORTED,
]);

// is_coexistence to send for a completion. Only a FINISH tells coexistence
// apart; anything else is unknown, and null (never false) lets
// Whatsapp::WebhookSetupService fall back to Meta's health data, since an
// explicit false skips that check.
export const coexistenceSignal = result =>
  result?.type === SIGNUP_RESULT.FINISH ? result.isCoexistence : null;

// What Meta reported for the completion (#1315): the terminal event and the payload
// version. Sent with the code so the backend records how each number was connected;
// without it a v4 signup and an older one leave the same trace.
export const signupTrace = data => ({
  signup_event: typeof data?.event === 'string' ? data.event : '',
  signup_version: data?.version == null ? '' : String(data.version),
});

// Maps a WA_EMBEDDED_SIGNUP payload onto the outcomes callers act on. v4 spells the
// explicit failure event `ERROR` where v3 used `error`, and also reports user-facing
// failures as a CANCEL carrying an error_message — a bare CANCEL is a deliberate
// dismissal, so the two have to be told apart rather than both read as "cancelled".
export const classifySignupEvent = data => {
  const event = data?.event;
  if (typeof event !== 'string') return { type: SIGNUP_RESULT.IGNORE };

  // Meta puts the reason in data.data.error_message (#225, Royalty incident); the
  // top-level read is a fallback for older payload shapes. Reading only the top
  // level would also downgrade a CANCEL that carries a reason to a silent cancel.
  const errorMessage = data?.data?.error_message || data?.error_message;

  if (FINISH_EVENTS.includes(event)) {
    return {
      type: SIGNUP_RESULT.FINISH,
      isCoexistence: event === COEXISTENCE_FINISH_EVENT,
    };
  }

  if (UNSUPPORTED_FINISH_EVENTS.includes(event)) {
    return { type: SIGNUP_RESULT.UNSUPPORTED };
  }

  if (event.toUpperCase() === 'ERROR') {
    return { type: SIGNUP_RESULT.ERROR, errorMessage };
  }

  if (event === 'CANCEL') {
    return errorMessage
      ? { type: SIGNUP_RESULT.ERROR, errorMessage }
      : { type: SIGNUP_RESULT.CANCEL };
  }

  return { type: SIGNUP_RESULT.IGNORE };
};

export const createMessageHandler = onEmbeddedSignupData => {
  return event => {
    if (!event.origin.endsWith('facebook.com')) return;

    try {
      let data;
      if (typeof event.data === 'string') {
        data = JSON.parse(event.data);
      } else if (typeof event.data === 'object' && event.data !== null) {
        data = event.data;
      } else {
        return;
      }

      if (data.type === 'WA_EMBEDDED_SIGNUP') {
        onEmbeddedSignupData(data);
      }
    } catch {
      // Ignore non-JSON or irrelevant messages
    }
  };
};

export const EMBEDDED_SIGNUP_VERSION = 'v4';

export const initWhatsAppEmbeddedSignup = configId => {
  return new Promise((resolve, reject) => {
    window.FB.login(
      response => {
        if (response.authResponse && response.authResponse.code) {
          resolve(response.authResponse.code);
        } else if (response.error) {
          reject(new Error(response.error));
        } else {
          reject(new Error('Login cancelled'));
        }
      },
      {
        config_id: configId,
        response_type: 'code',
        override_default_response_type: true,
        extras: {
          setup: {},
          // Do NOT drop `featureType`: it selects Meta's Coexistence flow,
          // which is what makes the WhatsApp Business app's message history
          // importable. Whatsapp::EmbeddedSignupService fires
          // HistorySyncService right after the channel is created, and Meta
          // only honours that within a 24h window opened by this flow.
          featureType: 'whatsapp_business_app_onboarding',
          // #3684: the flow version is pinned here. Meta retired Embedded Signup v2/v3 on 15/10/2026
          // and ignores `sessionInfoVersion` since v4 (it was '3', now dropped). Left unset, the
          // version is whatever Meta serves by default. v5's FINISH (messaging_account_ids in
          // place of waba_id) is already read by wabaIdFrom and Whatsapp::EmbeddedSignupService
          // (#3829); moving to v5 waits on a real signup test with a Meta test account.
          version: EMBEDDED_SIGNUP_VERSION,
        },
      }
    );
  });
};

export const setupFacebookSdk = async (appId, apiVersion) => {
  const version = apiVersion || 'v22.0';
  await loadFacebookSdk();
  await initializeFacebook(appId, version);
};
