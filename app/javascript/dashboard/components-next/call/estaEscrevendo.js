const CAMPOS = 'input, textarea, [contenteditable="true"]';

export const estaEscrevendo = () =>
  Boolean(document.activeElement?.matches(CAMPOS));

const calar = evento => evento.stopImmediatePropagation();
const SAIDAS = ['blur', 'focusout'];

// Baixa o teclado do celular sem o campo achar que a pessoa terminou: há campo que
// salva, fecha ou guarda a palavra quando perde o foco, e o texto ainda está pela
// metade. O aviso de que ela saiu fica para quando ela mexer em outro lugar.
export const baixarTeclado = () => {
  const campo = document.activeElement;
  SAIDAS.forEach(nome => window.addEventListener(nome, calar, true));
  campo.blur();
  SAIDAS.forEach(nome => window.removeEventListener(nome, calar, true));

  const aoMexer = ({ target, defaultPrevented }) => {
    // Como no navegador: a lista de sugestões impede o `mousedown` para o campo não perder o foco.
    if (defaultPrevented || target.closest?.('[data-ligacao-na-frente]'))
      return;
    window.removeEventListener('mousedown', aoMexer);
    window.removeEventListener('focusin', aoMexer);
    if (campo.contains(target) || !campo.isConnected) return;
    campo.dispatchEvent(new FocusEvent('focusout', { bubbles: true }));
    campo.dispatchEvent(new FocusEvent('blur'));
  };
  window.addEventListener('mousedown', aoMexer);
  window.addEventListener('focusin', aoMexer);
};
