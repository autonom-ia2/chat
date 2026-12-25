// #4255 — quem sai da conferência para mudar quando a equipe é chamada volta com
// o que já tinha marcado. Fica só na memória da página e vale para uma volta.
let guardado = null;

export const guardarRascunho = (inboxId, form) => {
  guardado = { inboxId: String(inboxId), form };
};

export const pegarRascunho = inboxId => {
  const form = guardado?.inboxId === String(inboxId) ? guardado.form : null;
  guardado = null;
  return form;
};
