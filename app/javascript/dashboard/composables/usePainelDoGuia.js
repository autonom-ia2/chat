import { readonly, ref } from 'vue';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { LocalStorage } from 'shared/helpers/localStorage';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import wootConstants from 'dashboard/constants/globals';

// O painel do Guia, aberto ou fechado NESTE aparelho (#4084). Antes o estado ia
// para as preferências da pessoa: deixado aberto no computador, o Guia cobria a
// tela inteira do celular dela.
//
// No computador ele fica ao lado da tela e continua aberto depois de recarregar.
// No celular ele ocupa a tela, então a página sempre começa com ele fechado.
const naTelaPequena = () =>
  window.innerWidth < wootConstants.SMALL_SCREEN_BREAKPOINT;

const aberto = ref(false);
let lido = false;

const definir = valor => {
  aberto.value = valor;
  LocalStorage.set(LOCAL_STORAGE_KEYS.GUIA_ABERTO, valor && !naTelaPequena());
};

// Uma vez por página. Computador que ainda não guardou nada herda o que valia
// antes: quem deixou o Guia aberto o encontra aberto.
const lerDesteAparelho = preferencias => {
  if (lido) return;
  lido = true;
  if (naTelaPequena()) return;
  const guardado = LocalStorage.get(LOCAL_STORAGE_KEYS.GUIA_ABERTO);
  definir(guardado ?? preferencias?.is_autonomia_guide_panel_open === true);
};

export function usePainelDoGuia() {
  const { uiSettings, updateUISettings } = useUISettings();
  lerDesteAparelho(uiSettings.value);

  // O copiloto e o contato saem: os três não cabem lado a lado.
  const abrir = (preferencias = {}) => {
    definir(true);
    updateUISettings({
      is_autonomia_copilot_panel_open: false,
      is_contact_sidebar_open: false,
      ...preferencias,
    });
  };

  const fechar = () => definir(false);

  return { aberto: readonly(aberto), abrir, fechar };
}
