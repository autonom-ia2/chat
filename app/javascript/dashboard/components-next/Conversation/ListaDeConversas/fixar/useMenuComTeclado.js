// #3363 — o menu da conversa pelo teclado, no padrão WAI-ARIA de menu: setas, Home, End, Enter, espaço e Esc. A seta para
// a direita abre as opções de um item e a da esquerda volta. No toque, quem abre e fecha é o próprio item
// (menuItemWithSubmenu), e uma opção aberta fecha a outra.
import {
  nextTick,
  onBeforeUpdate,
  onMounted,
  onUpdated,
  provide,
  ref,
} from 'vue';

export const CHAVE_DO_SUBMENU = 'submenuAberto';

const MENU = '[role="menu"]';
const ITEM = '[role="menuitem"]';

const menuDe = elemento => elemento.closest(MENU);
const itensDe = menu =>
  [...menu.querySelectorAll(ITEM)].filter(
    item =>
      menuDe(item) === menu && item.getAttribute('aria-disabled') !== 'true'
  );
const focar = elemento => elemento?.focus();

export function useMenuComTeclado(raiz, fechar) {
  const submenuAberto = ref(null);
  provide(CHAVE_DO_SUBMENU, submenuAberto);

  const abrirSubmenu = async item => {
    submenuAberto.value = item.dataset.submenu;
    await nextTick();
    const submenu = item.querySelector(MENU);
    focar(submenu?.querySelector('input') || submenu?.querySelector(ITEM));
  };
  const voltarAoItem = submenu => {
    submenuAberto.value = null;
    focar(submenu.closest(ITEM));
  };

  const aoTeclar = evento => {
    const { key, target } = evento;
    const menu = menuDe(target) || raiz.value;
    const noSubmenu = menu !== raiz.value;
    const itens = itensDe(menu);
    const item = itens.find(candidato => candidato === target);
    const lugar = itens.indexOf(item);
    const escrevendo = target.tagName === 'INPUT';

    const acoes = {
      ArrowDown: () => focar(itens[(lugar + 1) % itens.length]),
      ArrowUp: () => focar(itens[lugar > 0 ? lugar - 1 : itens.length - 1]),
      Escape: () => (noSubmenu ? voltarAoItem(menu) : fechar()),
      Tab: fechar,
    };
    if (!escrevendo) {
      const acionar = () =>
        item?.dataset.submenu ? abrirSubmenu(item) : item?.click();
      Object.assign(acoes, {
        Home: () => focar(itens[0]),
        End: () => focar(itens.at(-1)),
        Enter: acionar,
        ' ': acionar,
      });
      if (item?.dataset.submenu) acoes.ArrowRight = acionar;
      if (noSubmenu) acoes.ArrowLeft = () => voltarAoItem(menu);
    }
    if (!acoes[key]) return;
    evento.preventDefault();
    evento.stopPropagation();
    acoes[key]();
  };

  // Depois do ContextMenu, que põe o foco na caixa de fora ao abrir.
  onMounted(() =>
    setTimeout(() => raiz.value && focar(itensDe(raiz.value)[0]))
  );

  // Marcar uma etiqueta a leva para o começo da lista. O navegador tira o foco de quem muda de lugar, e o menu fecharia:
  // o foco espera na caixa do menu e volta ao mesmo item.
  let emFoco = null;
  onBeforeUpdate(() => {
    emFoco = document.activeElement?.closest(`${MENU} ${MENU} ${ITEM}`);
    if (!raiz.value?.contains(emFoco)) emFoco = null;
    if (emFoco) focar(raiz.value);
  });
  onUpdated(() => {
    if (emFoco?.isConnected) focar(emFoco);
    emFoco = null;
  });

  return { aoTeclar };
}
