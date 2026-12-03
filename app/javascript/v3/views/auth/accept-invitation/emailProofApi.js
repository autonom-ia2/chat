// The page opens the password form when this takes too long: it must never hold the person on a spinner.
const CHECK_TIMEOUT_MS = 8000;

const request = async (baseUrl, body, signal) => {
  const response = await fetch(
    `${baseUrl}/auth/product-invitations/email-proof`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
      signal,
    }
  );
  const payload = await response.json().catch(() => ({}));
  return { ok: response.ok, payload, code: payload?.error?.code };
};

export const checkEmailProof = async (baseUrl, { token, emailProof }) => {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), CHECK_TIMEOUT_MS);
  try {
    return await request(
      baseUrl,
      { action: 'check', token, emailProof: emailProof || undefined },
      controller.signal
    );
  } finally {
    clearTimeout(timer);
  }
};

export const sendEmailCode = (baseUrl, token) =>
  request(baseUrl, { action: 'send', token });

export const verifyEmailCode = (baseUrl, { token, code }) =>
  request(baseUrl, { action: 'verify', token, code });
