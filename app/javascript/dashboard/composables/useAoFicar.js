import { tryOnScopeDispose } from '@vueuse/core';

// #3401: quem passa rápido pela lista não pede etiquetas, participantes, anexos, conversas vizinhas e cards das conversas que
// ficaram para trás. A primeira abertura e a seguinte (o clique errado) saem na hora; da terceira troca seguida em diante, o
// pedido só sai quando a pessoa fica na conversa. As mensagens e a marca de leitura não passam por aqui.
export const ESPERA_DE_QUEM_PASSA = 1000;
// Quem passa rápido também dá paradas curtas: a contagem só recomeça depois de uma parada maior que a espera.
export const PARADA_QUE_RECOMECA = 2000;
const TROCAS_NA_HORA = 2;

let trocasSeguidas = 0;
let recomeco = null;
let espera = null;
const aoFicar = new Set();

const ficou = () => {
  espera = null;
  const pedidos = [...aoFicar];
  aoFicar.clear();
  pedidos.forEach(pedir => pedir());
};

// Chamada antes de a conversa nova entrar na tela, para quem pede os dados dela já encontrar a resposta.
export function trocouDeConversa() {
  trocasSeguidas += 1;
  clearTimeout(recomeco);
  recomeco = setTimeout(() => {
    trocasSeguidas = 0;
  }, PARADA_QUE_RECOMECA);
  if (trocasSeguidas <= TROCAS_NA_HORA) return;
  clearTimeout(espera);
  espera = setTimeout(ficou, ESPERA_DE_QUEM_PASSA);
}

// `pedir` é sempre a mesma função e lê a conversa na hora em que roda: guardada duas vezes, roda uma só, com a conversa aberta.
export function useAoFicar() {
  const meus = new Set();
  tryOnScopeDispose(() => meus.forEach(pedir => aoFicar.delete(pedir)));

  return pedir => {
    if (!espera) {
      pedir();
      return;
    }
    meus.add(pedir);
    aoFicar.add(pedir);
  };
}
