// #3719 PR 3c (decisão 15) — a página Cotação abre na conta: a marca do super admin ou o plano, inclusive em pausa ou
// com a Cotação bloqueada (`autonomia_insurance_pagina`), ou a oferta, só para quem administra a conta
// (`autonomia_insurance_oferta`). O menu e o guarda da rota leem daqui; o ENV master é conferido por quem chama.
export const cotacaoAbre = (account, administrador) =>
  account?.autonomia_insurance_enabled === true ||
  account?.autonomia_insurance_pagina === true ||
  (administrador === true && account?.autonomia_insurance_oferta === true);

// Sem a página e com a oferta: a página mostra a oferta no lugar das abas.
export const soAOferta = account =>
  account?.autonomia_insurance_pagina !== true &&
  account?.autonomia_insurance_enabled !== true &&
  account?.autonomia_insurance_oferta === true;
