import store from 'dashboard/store';
import {
  ROTA_DA_OFERTA,
  prospeccaoAbre,
  soAOfertaDaProspeccao,
} from './prospecting/prospeccaoAbre';

// Link direto / F5: o guarda roda antes de a store ter a conta, e o getter volta
// vazio; sem esperar, a rota mandava para home com o recurso ligado (Cotação em
// 03/09, Prospecção e Agentes na #675, Prospecção › Configurações na #1618).
// Carrega a conta antes de decidir. Se ela não carregar, o guarda segue sem conta
// e redireciona, como antes.
export const contaDaRota = async to => {
  const accountId = Number(to.params.accountId);
  const account = store.getters['accounts/getAccount'](accountId);
  if (account?.id) return account;
  try {
    await store.dispatch('accounts/get');
  } catch {
    return null;
  }
  return store.getters['accounts/getAccount'](accountId);
};

// O papel vem da conta do endereço (`to`): no guarda, a rota da store ainda é a
// de antes, e o `getCurrentRole` leria a conta errada (ou nenhuma, no F5).
export const papelNaConta = to =>
  (store.getters.getCurrentUser?.accounts || []).find(
    conta => conta.id === Number(to.params.accountId)
  )?.role;

// Prospecção é ligada por conta (`autonomia_prospecting_enabled`: a marca do
// super admin ou o plano, #3912); com a conta desligada, a rota vai para home,
// como o 404 do backend. #3912 PR 2: sem ela e com a oferta, quem administra a
// conta vai para a oferta (link guardado, favorito), sem beco sem saída.
export const ensureProspectingEnabled = async (to, _from, next) => {
  const account = await contaDaRota(to);

  if (prospeccaoAbre(account)) {
    next();
    return;
  }
  if (soAOfertaDaProspeccao(account, papelNaConta(to) === 'administrator')) {
    next({ name: ROTA_DA_OFERTA, params: { accountId: to.params.accountId } });
    return;
  }
  next({ name: 'home', params: to.params });
};

// A página da oferta (#3912 PR 2): só quem administra a conta sem a Prospecção
// e com a oferta. Com a Prospecção já aberta (começou em outra aba, ou o suporte
// ligou), segue para `destino`, o começo dela; sem nenhuma das duas, home.
export const ensureOfertaDaProspeccao = destino => async (to, _from, next) => {
  const account = await contaDaRota(to);

  if (prospeccaoAbre(account)) {
    next({ name: destino(to), params: { accountId: to.params.accountId } });
    return;
  }
  if (soAOfertaDaProspeccao(account, papelNaConta(to) === 'administrator')) {
    next();
    return;
  }
  next({ name: 'home', params: to.params });
};
