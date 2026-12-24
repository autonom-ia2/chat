import { useEventListener } from '@vueuse/core';
import { focaveisDe } from 'dashboard/components-next/NovaConversa/useFocoPreso';

// #4168 — a gaveta prende o Tab dentro dela, e quem usa o teclado não chegaria ao
// cartão da ligação. Com uma gaveta aberta, ele entra na volta: do último campo da
// gaveta para o cartão, e do cartão para o primeiro. Na janela nativa não precisa:
// o cartão está dentro dela. Ouvido antes de todos, porque cada gaveta prende o
// Tab do seu jeito.
const GAVETAS = '.modal-mask, [aria-modal="true"]';

const gavetaDaFrente = () =>
  document.activeElement?.closest(GAVETAS) ||
  [...document.querySelectorAll(GAVETAS)]
    .filter(el => el.getClientRects().length)
    .at(-1);

export const useTecladoDaLigacao = (raiz, gavetaAberta) => {
  const aoTeclar = evento => {
    if (evento.key !== 'Tab' || !gavetaAberta.value) return;
    const cartao = focaveisDe(raiz.value);
    if (!cartao.length) return;
    const gaveta = gavetaDaFrente();
    const daGaveta = focaveisDe(gaveta);
    // O filtro aberto não prende o Tab: ali ele segue sozinho.
    if (!daGaveta.length) return;
    const atual = document.activeElement;
    const irPara = el => {
      evento.preventDefault();
      evento.stopImmediatePropagation();
      el?.focus();
    };

    const [saida, entrada] = evento.shiftKey ? [0, -1] : [-1, 0];
    if (raiz.value.contains(atual)) {
      if (atual === cartao.at(saida)) irPara(daGaveta.at(entrada));
      // No meio do cartão o Tab segue sozinho, sem a gaveta puxar o foco de volta.
      else evento.stopImmediatePropagation();
      return;
    }
    const naPonta =
      atual === daGaveta.at(saida) || (evento.shiftKey && atual === gaveta);
    if (naPonta) irPara(cartao.at(entrada));
  };
  useEventListener(window, 'keydown', aoTeclar, { capture: true });
};
