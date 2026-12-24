const CAMPOS = 'input, textarea, [contenteditable="true"]';

export const estaEscrevendo = () =>
  Boolean(document.activeElement?.matches(CAMPOS));

const calar = evento => evento.stopImmediatePropagation();

// Baixa o teclado do celular sem o campo achar que a pessoa terminou: há campo que
// salva ou fecha quando perde o foco, e o texto ainda está pela metade.
export const baixarTeclado = () => {
  const saidas = ['blur', 'focusout'];
  saidas.forEach(nome => window.addEventListener(nome, calar, true));
  document.activeElement.blur();
  saidas.forEach(nome => window.removeEventListener(nome, calar, true));
};
