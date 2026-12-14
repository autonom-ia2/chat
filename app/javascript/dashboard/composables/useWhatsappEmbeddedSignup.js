import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  setupFacebookSdk,
  initWhatsAppEmbeddedSignup,
  createMessageHandler,
  isValidBusinessData,
  wabaIdFrom,
  classifySignupEvent,
  coexistenceSignal,
  signupTrace,
  COMPLETION_RESULTS,
  SIGNUP_RESULT,
} from 'dashboard/routes/dashboard/settings/inbox/channels/whatsapp/utils';

// Drives Meta's WhatsApp embedded-signup popup (Facebook JS SDK). FB.login()
// resolves an auth `code` while the WABA identifiers (waba_id or, in v5,
// messaging_account_ids, and phone_number_id)
// arrive separately over a postMessage event — order isn't guaranteed, so we
// hold both and resolve once both are present.
//
// `runEmbeddedSignup` returns the signup credentials; the caller exchanges them
// for an inbox via `inboxes/createWhatsAppEmbeddedSignup` and owns its own UX
// (alerts, navigation, etc). Resolves `null` when the user cancels the popup;
// rejects on SDK load or signup errors. The window listener is scoped to a
// single run, so this is safe to call from anywhere without lifecycle wiring.
//
// Meta signals a completed signup with a different event per flow (#225). The
// events classifySignupEvent reports as UNSUPPORTED (FINISH_ONLY_WABA,
// FINISH_OBO_MIGRATION, FINISH_GRANT_ONLY_API_ACCESS) still go to the backend
// here, as before 4.18.0: Whatsapp::PhoneInfoService uses the WABA's only number
// or fails with a clear error when there are none or several, so refusing them
// up front would break a signup that works today.

// #1228: there is no short deadline while the person is still inside Meta's window.
// A 5-minute cap counted from FB.login reported an error for coexistence signups that
// Meta completed (terms, QR code, history import and permission review take longer),
// and the inbox was left connected at Meta but without webhooks. The short deadline
// only starts once FB.login returns the code, i.e. the popup is done: Meta closes its
// popup without the FINISH event in some failure modes, and without a deadline the
// caller would spin with no way to tell the user why. The long cap only guards a popup
// that never answers at all.
export const FINISH_AFTER_CODE_MS = 60 * 1000;
export const SIGNUP_SAFETY_CAP_MS = 30 * 60 * 1000;
export const SIGNUP_TIMEOUT_CODE = 'WHATSAPP_SIGNUP_TIMEOUT';

export function useWhatsappEmbeddedSignup() {
  const { t } = useI18n();
  const isAuthenticating = ref(false);
  // #3651: opens Meta's popup again inside the run in progress, for when the first one got lost behind the page. Both
  // popups stay valid: the first auth code to arrive, from either of them, is the one used, so finishing the old popup
  // still connects the number.
  let reopenCurrent = () => {};
  const reopenEmbeddedSignup = () => reopenCurrent();

  const runEmbeddedSignup = () => {
    if (isAuthenticating.value) return Promise.resolve(null);
    isAuthenticating.value = true;

    return new Promise((resolve, reject) => {
      let authCode = null;
      let businessData = null;
      let completionEvent = null;
      let isCoexistence = false;
      let settled = false;
      let messageHandler;
      let lastEvent = null;

      let safetyTimeoutId;
      let finishTimeoutId;

      const settle = (fn, value) => {
        if (settled) return;
        settled = true;
        clearTimeout(safetyTimeoutId);
        clearTimeout(finishTimeoutId);
        window.removeEventListener('message', messageHandler);
        isAuthenticating.value = false;
        reopenCurrent = () => {};
        fn(value);
      };

      // Popups opened in this run and not answered yet: closing one while another is still open is not a cancel.
      let openPopups = 0;
      let reopened = false;
      // Meta's refusal in one popup while another is still open: it is what the person hears if no popup brings a code.
      let earlierError = null;

      const failWithTimeout = () => {
        // Name what is missing: this is the difference between a silent hang
        // and an actionable report from whoever hit it.
        const missing = [
          authCode ? null : 'auth code',
          businessData ? null : 'business data',
        ]
          .filter(Boolean)
          .join(' and ');
        const error = new Error(
          `WhatsApp signup timed out waiting for ${missing} (last event: ${lastEvent || 'none'})`
        );
        // Callers tell this apart from a refusal: Meta may have finished on its side.
        error.code = SIGNUP_TIMEOUT_CODE;
        settle(reject, error);
      };

      safetyTimeoutId = setTimeout(failWithTimeout, SIGNUP_SAFETY_CAP_MS);

      // Both the auth code and the business data arrive asynchronously and in
      // no fixed order; only resolve once we're holding both.
      const resolveIfReady = () => {
        if (!authCode || !businessData) return;
        settle(resolve, {
          code: authCode,
          business_id: businessData.business_id || '',
          waba_id: wabaIdFrom(businessData),
          phone_number_id: businessData.phone_number_id || '',
          is_coexistence: isCoexistence,
          ...signupTrace(completionEvent),
        });
      };

      messageHandler = createMessageHandler(data => {
        lastEvent = data.event;
        const result = classifySignupEvent(data);

        if (COMPLETION_RESULTS.includes(result.type)) {
          // Keep the first terminal event: a coexistence FINISH must win over a
          // later normal FINISH that can arrive before the auth code is known.
          if (businessData) return;
          if (!isValidBusinessData(data.data)) {
            const invalidData = t(
              'INBOX_MGMT.ADD.WHATSAPP.EMBEDDED_SIGNUP.INVALID_BUSINESS_DATA'
            );
            settle(reject, new Error(invalidData));
            return;
          }
          businessData = data.data;
          completionEvent = data;
          isCoexistence = coexistenceSignal(result);
          resolveIfReady();
        } else if (result.type === SIGNUP_RESULT.CANCEL) {
          // After a reopen, a bare CANCEL may come from the popup the person abandoned: the FB.login callbacks decide
          // the cancel then, once no popup of this run is left open.
          if (reopened) return;
          settle(resolve, null);
        } else if (result.type === SIGNUP_RESULT.ERROR) {
          // classifySignupEvent reads Meta's reason from data.data.error_message.
          const signupError = t(
            'INBOX_MGMT.ADD.WHATSAPP.EMBEDDED_SIGNUP.SIGNUP_ERROR'
          );
          settle(reject, new Error(result.errorMessage || signupError));
        }
      });

      window.addEventListener('message', messageHandler);

      const askForCode = async () => {
        openPopups += 1;
        try {
          const code = await initWhatsAppEmbeddedSignup(
            window.chatwootConfig?.whatsappConfigurationId
          );
          openPopups -= 1;
          if (settled || authCode) return;
          authCode = code;
          resolveIfReady();
          if (!settled) {
            finishTimeoutId = setTimeout(failWithTimeout, FINISH_AFTER_CODE_MS);
          }
        } catch (error) {
          openPopups -= 1;
          if (settled || authCode) return;
          if (!earlierError && error.message !== 'Login cancelled')
            earlierError = error;
          if (openPopups > 0) return;
          if (earlierError && !businessData) {
            settle(reject, earlierError);
            return;
          }
          // FB.login() rejects with 'Login cancelled' when the user dismisses
          // the popup — treat it as a cancel rather than an error.
          if (error.message === 'Login cancelled' && businessData) {
            // #1228: Meta already reported the signup as finished, so this is not a
            // cancel; without the code it cannot be saved, and the caller must not
            // tell the user that nothing happened.
            failWithTimeout();
          } else if (error.message === 'Login cancelled') {
            settle(resolve, null);
          } else {
            settle(reject, error);
          }
        }
      };

      (async () => {
        try {
          await setupFacebookSdk(
            window.chatwootConfig?.whatsappAppId,
            window.chatwootConfig?.whatsappApiVersion
          );
        } catch (error) {
          settle(reject, error);
          return;
        }
        if (settled) return;
        reopenCurrent = () => {
          if (settled || authCode) return;
          reopened = true;
          askForCode();
        };
        askForCode();
      })();
    });
  };

  return { isAuthenticating, runEmbeddedSignup, reopenEmbeddedSignup };
}
