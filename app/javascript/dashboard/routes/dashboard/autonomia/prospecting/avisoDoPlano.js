import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { inicioDaProspeccao } from './prospeccaoAbre';

// #3912 PR 4 — o aviso da Prospecção no sino: o último dia grátis e a pausa das buscas novas
// (`Autonomia::Prospecting::AvisoDoPlano`). Só vai para quem administra a conta. Ao tocar, marca como lido (o mesmo
// caminho do aviso da Cotação, `insurance/avisoDoPlano.js`) e abre o começo da Prospecção, onde está a faixa com o
// "OK, quero continuar".
export const AVISO_DO_PLANO_DA_PROSPECCAO = 'prospeccao_plano';

export const destinoDoAvisoDaProspeccao = store => ({
  name: inicioDaProspeccao({
    novaOn: store.getters['accounts/isFeatureEnabledonAccount'](
      store.getters.getCurrentAccountId,
      FEATURE_FLAGS.PROSPECCAO_NOVA
    ),
    podeBuscar: true,
  }),
});
