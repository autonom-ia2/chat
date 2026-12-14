// #3719 PR 4 (decisão 8) — a pílula do item Cotação no menu. A situação vem pronta do servidor
// (`autonomia_insurance_menu` na conta, `Autonomia::Insurance::Menu`), com a mesma regra da faixa da página; aqui só
// vira texto e tom. Verde enquanto há dias grátis; âmbar quando pede ação (último dia grátis, em pausa). Sem situação
// (deu o OK, pagando, liberado): sem pílula.
export const TOM = { VERDE: 'verde', AMBAR: 'ambar' };

const diasGratis = (menu, t) => {
  const dias = Number(menu.dias) || 0;
  if (dias > 0) {
    return {
      texto: t('FORK_SIDEBAR.COTACAO.DIAS_GRATIS', { count: dias }, dias),
      tom: TOM.VERDE,
    };
  }
  // A oferta sem dias grátis continua sendo novidade; os dias guardados zerados não têm o que mostrar.
  return menu.pilula === 'oferta'
    ? { texto: t('FORK_SIDEBAR.COTACAO.NOVO'), tom: TOM.VERDE }
    : null;
};

export const pilulaDaCotacao = (menu, t) => {
  switch (menu?.pilula) {
    case 'oferta':
    case 'gratis':
      return diasGratis(menu, t);
    case 'ultimo_dia':
      return { texto: t('FORK_SIDEBAR.COTACAO.ULTIMO_DIA'), tom: TOM.AMBAR };
    case 'pausa':
      return { texto: t('FORK_SIDEBAR.COTACAO.EM_PAUSA'), tom: TOM.AMBAR };
    default:
      return null;
  }
};
