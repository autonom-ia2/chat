import { onBeforeUnmount, watch } from 'vue';
import { useDebounceFn } from '@vueuse/core';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';

// O Guia lê a empresa em segundo plano, e cada fato chega sozinho.
const ESPERA_MS = 500;
// Falhou a busca: tenta de novo em silêncio, porque o sinal não vem outra vez.
const NOVAS_TENTATIVAS_MS = [2000, 5000, 15000];

// #4082 — a lista do que o Guia anotou se atualiza sozinha quando chega linha nova, sem aviso e sem "carregando".
// Enquanto a pessoa corrige ou apaga (`ocupada`), nada se move: a lista nova entra quando ela termina.
export function useAnotacoesEmDia({ ocupada, buscar, aplicar }) {
  let pendente = false;
  let emVoo = false;
  let rodada = 0;
  let falhas = 0;
  let relogio = null;
  let fechada = false;

  const atualizar = async () => {
    clearTimeout(relogio);
    if (ocupada.value) {
      pendente = true;
      return;
    }
    pendente = false;
    emVoo = true;
    rodada += 1;
    const minha = rodada;
    try {
      const { data } = await buscar();
      if (minha === rodada) {
        aplicar(data);
        falhas = 0;
      }
    } catch {
      // A lista que está na tela continua valendo.
      const espera = NOVAS_TENTATIVAS_MS[falhas];
      if (minha === rodada && !fechada && espera) {
        falhas += 1;
        relogio = setTimeout(atualizar, espera);
      }
    } finally {
      if (minha === rodada) emVoo = false;
    }
  };

  watch(
    ocupada,
    agora => {
      if (agora) {
        // O que já foi pedido pode voltar sem o que ela está mudando: descarta e pede de novo no fim.
        pendente = pendente || emVoo;
        emVoo = false;
        rodada += 1;
      } else if (pendente) {
        atualizar();
      }
    },
    { flush: 'sync' }
  );

  const chegou = useDebounceFn(() => {
    if (fechada) return;
    falhas = 0;
    atualizar();
  }, ESPERA_MS);
  useEmitter(BUS_EVENTS.GUIDE_MEMORIA_UPDATED, chegou);
  // Sem conexão, o sinal se perde.
  useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT_COMPLETED, chegou);

  onBeforeUnmount(() => {
    fechada = true;
    // O que ela pediu antes de sair da tela chegaria velho na lista que ficou.
    rodada += 1;
    clearTimeout(relogio);
  });

  return { atualizar };
}
