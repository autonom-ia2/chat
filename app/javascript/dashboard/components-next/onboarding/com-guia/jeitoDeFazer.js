import { ref } from 'vue';

// A conta em que a pessoa preferiu a lista ("Fazer sozinho"). Fora da tela
// porque o painel a remonta quando o Guia muda a conta.
export const contaQueFazSozinha = ref(null);
