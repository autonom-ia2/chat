// #3911 — a pessoa ainda está nesta tela? As configurações guardam as telas abertas (keep-alive): sair não desmonta, então
// quem espera uma resposta (o login, a criação do canal) pergunta antes de levar a pessoa para outro lugar.
import { getCurrentInstance, onBeforeUnmount } from 'vue';

export const useNaTela = () => {
  const instancia = getCurrentInstance();
  // O Vue pode reativar a tela guardada depois de desmontar a etapa de dentro: quem saiu não volta.
  let saiuDeVez = false;
  onBeforeUnmount(() => {
    saiuDeVez = true;
  });
  return () => {
    if (saiuDeVez) return false;
    let atual = instancia;
    while (atual) {
      if (atual.isDeactivated) return false;
      atual = atual.parent;
    }
    return true;
  };
};
