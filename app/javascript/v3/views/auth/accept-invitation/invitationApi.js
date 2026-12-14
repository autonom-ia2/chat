// Opening the page must not hold anyone: after this it goes on to the password.
export const OPEN_TIMEOUT_MS = 8000;
// The person is waiting for an answer to something they asked: after this they can try again.
const ACTION_TIMEOUT_MS = 30000;

export const fetchJson = async (url, options, timeout) => {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeout);
  try {
    const response = await fetch(url, {
      ...options,
      signal: controller.signal,
    });
    const payload = await response.json().catch(() => ({}));
    return { ok: response.ok, payload, code: payload?.error?.code };
  } finally {
    clearTimeout(timer);
  }
};

const emailProof = (baseUrl, body, timeout) =>
  fetchJson(
    `${baseUrl}/auth/product-invitations/email-proof`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
    },
    timeout
  );

export const checkEmailProof = (baseUrl, { token, proof }) =>
  emailProof(
    baseUrl,
    { action: 'check', token, emailProof: proof || undefined },
    OPEN_TIMEOUT_MS
  );

export const sendEmailCode = (baseUrl, token) =>
  emailProof(baseUrl, { action: 'send', token }, ACTION_TIMEOUT_MS);

export const verifyEmailCode = (baseUrl, { token, code }) =>
  emailProof(baseUrl, { action: 'verify', token, code }, ACTION_TIMEOUT_MS);
