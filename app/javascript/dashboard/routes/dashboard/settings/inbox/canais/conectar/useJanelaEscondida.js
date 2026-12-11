import { onBeforeUnmount, ref, watch } from 'vue';

// A janela do Facebook pode ficar atrás da tela (ou, no celular, em outra aba). Depois de um tempo esperando nela, a
// tela oferece abrir de novo, dentro da mesma tentativa: se a pessoa achar a janela antiga e terminar nela, vale igual.
// A janela aberta de novo também pode se perder: a contagem recomeça e a oferta volta.
export const NAO_VE_A_JANELA = 20 * 1000;

export const useJanelaEscondida = (naJanela, reabrir) => {
  const naoVeAJanela = ref(false);
  let espera = null;
  const contar = () => {
    clearTimeout(espera);
    naoVeAJanela.value = false;
    if (naJanela.value)
      espera = setTimeout(() => {
        naoVeAJanela.value = true;
      }, NAO_VE_A_JANELA);
  };
  watch(naJanela, contar);
  onBeforeUnmount(() => clearTimeout(espera));

  const abrirAJanelaDeNovo = () => {
    reabrir();
    contar();
  };
  return { naoVeAJanela, abrirAJanelaDeNovo };
};
