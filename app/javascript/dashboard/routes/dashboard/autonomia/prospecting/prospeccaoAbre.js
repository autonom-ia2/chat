import { ROTAS } from './achar/utils/acharRotas';

// #3912 PR 2 — a Prospecção na conta, no desenho da Cotação (`insurance/cotacaoAbre.js`): ela abre com a marca do super
// admin ou o plano (`autonomia_prospecting_enabled`, inclusive com as buscas novas pausadas); sem ela, quem administra a
// conta vê a oferta (`autonomia_prospecting_oferta`). O menu e os guardas das rotas leem daqui, com o mesmo contrato do
// backend (`Prospecting::Config`).
export const prospeccaoAbre = account =>
  account?.autonomia_prospecting_enabled === true;

// Sem a Prospecção e com a oferta, só para quem administra: o menu leva à oferta, e as rotas da Prospecção também.
export const soAOfertaDaProspeccao = (account, administrador) =>
  administrador === true &&
  !prospeccaoAbre(account) &&
  account?.autonomia_prospecting_oferta === true;

export const ROTA_DA_OFERTA = 'autonomia_prospecting_oferta';

// Onde a Prospecção começa: as telas novas com a flag `prospeccao_nova` (quem busca abre "Achar empresas"; quem só vê,
// "Suas buscas"), as de sempre sem ela.
export const inicioDaProspeccao = ({ novaOn, podeBuscar }) => {
  if (!novaOn) return 'autonomia_prospecting_search';
  return podeBuscar ? ROTAS.PORTA : ROTAS.BUSCAS;
};
