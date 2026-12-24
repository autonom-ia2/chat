// A página "Meus seguros" (#4145) abre no 4G: a folha dela tem só as classes que ela usa. A configuração de sempre
// varre o painel inteiro.
import base from './tailwind.config';

export default {
  ...base,
  content: [
    './app/javascript/meus_seguros/**/*.vue',
    './app/javascript/public_booking_v2/components/ActionButton.vue',
  ],
};
