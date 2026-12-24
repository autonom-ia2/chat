const CAMPOS = 'input, textarea, [contenteditable="true"]';

export const estaEscrevendo = () =>
  Boolean(document.activeElement?.matches(CAMPOS));

const calar = evento => evento.stopImmediatePropagation();
const SAIDAS = ['blur', 'focusout'];
const TOQUES = ['pointerdown', 'mousedown', 'pointerup', 'click', 'focusin'];
const ESPERA_DO_TOQUE = 500;

// Baixa o teclado do celular sem o campo achar que a pessoa terminou: há campo que
// salva, fecha ou guarda a palavra quando perde o foco, e o texto ainda está pela
// metade. O aviso de que ela saiu fica para quando ela mexer em outro lugar.
export const baixarTeclado = () => {
  const campo = document.activeElement;
  SAIDAS.forEach(nome => window.addEventListener(nome, calar, true));
  campo.blur();
  SAIDAS.forEach(nome => window.removeEventListener(nome, calar, true));

  // Como no navegador, tocar em outro lugar é sair do campo, menos quando quem foi tocado impede: a lista de sugestões
  // segura o foco assim. A captura vale também na janela antiga, que não deixa o `mousedown` subir, e o `click` vem
  // antes do botão tocado, que já encontra o texto salvo.
  // No iPhone, tocar numa área que não é botão pode não gerar `mousedown` nem `click`: só o `pointerup` chega, e a
  // espera dá tempo de saber se os outros vêm.
  let apertos = [];
  let espera;
  const parar = () => {
    clearTimeout(espera);
    // eslint-disable-next-line no-use-before-define
    TOQUES.forEach(nome => window.removeEventListener(nome, aoMexer, true));
  };
  const sair = target => {
    parar();
    if (campo.contains(target) || !campo.isConnected) return;
    campo.dispatchEvent(new FocusEvent('focusout', { bubbles: true }));
    campo.dispatchEvent(new FocusEvent('blur'));
  };
  const sairSeNinguemSegurou = target => {
    if (!apertos.some(aperto => aperto.defaultPrevented)) sair(target);
  };
  const aoMexer = evento => {
    const { type, target } = evento;
    if (target.closest?.('[data-ligacao-na-frente]')) return;
    if (type === 'pointerdown') apertos = [evento];
    else if (type === 'mousedown') apertos.push(evento);
    else if (type === 'pointerup') {
      clearTimeout(espera);
      espera = setTimeout(sairSeNinguemSegurou, ESPERA_DO_TOQUE, target);
    } else if (type === 'click') sairSeNinguemSegurou(target);
    else sair(target);
  };
  TOQUES.forEach(nome => window.addEventListener(nome, aoMexer, true));
};
