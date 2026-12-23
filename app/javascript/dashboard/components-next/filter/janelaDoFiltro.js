import { provideDropdownTeleport } from 'dashboard/components-next/dropdown-menu/base/provider';

const TELA_PEQUENA = 640;

// #4084 — no celular a janela do filtro rola por dentro. As listas de escolha abrem
// por fora dela, para não saírem cortadas.
export const usarListasForaDaJanela = () => {
  if (window.innerWidth < TELA_PEQUENA) provideDropdownTeleport();
};
