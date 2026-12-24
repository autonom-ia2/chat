const CAMPOS = 'input, textarea, [contenteditable="true"]';

export const estaEscrevendo = () =>
  Boolean(document.activeElement?.matches(CAMPOS));
