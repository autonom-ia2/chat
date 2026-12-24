const CAMPOS = 'input, textarea, [contenteditable="true"]';

export const estaEscrevendo = () =>
  Boolean(document.activeElement?.matches(CAMPOS));

const calar = evento => evento.stopImmediatePropagation();
const naJanela = (acao, nomes, ouvir) =>
  nomes.forEach(nome => window[`${acao}EventListener`](nome, ouvir, true));

// Baixa o teclado do celular sem o campo achar que a pessoa terminou: há campo que
// salva, fecha ou guarda a palavra quando perde o foco, e o texto ainda está pela
// metade. O aviso de que ela saiu fica para quando ela mexer em outro lugar.
export const baixarTeclado = () => {
  const campo = document.activeElement;
  naJanela('add', ['blur', 'focusout'], calar);
  campo.blur();
  naJanela('remove', ['blur', 'focusout'], calar);

  const aoMexer = ({ target }) => {
    if (target.closest?.('[data-ligacao-na-frente]')) return;
    naJanela('remove', ['pointerdown', 'focusin'], aoMexer);
    if (campo.contains(target) || !campo.isConnected) return;
    campo.dispatchEvent(new FocusEvent('focusout', { bubbles: true }));
    campo.dispatchEvent(new FocusEvent('blur'));
  };
  naJanela('add', ['pointerdown', 'focusin'], aoMexer);
};
