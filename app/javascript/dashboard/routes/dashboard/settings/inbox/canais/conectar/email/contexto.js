// #3793 PR 5 — o que as telas da jornada do e-mail dividem: o e-mail, a descoberta, a chave da conta, o "entrar" e o
// caminho entre os passos. Quem fornece é o ConectarEmail.vue.
import { inject } from 'vue';

export const CONTEXTO_DO_EMAIL = Symbol('conectarEmail');
export const useContextoDoEmail = () => inject(CONTEXTO_DO_EMAIL);
