import { computed, ref, shallowRef } from 'vue';
import { createSharedComposable } from '@vueuse/core';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';

// #3704 PR 2 — o estado da criação do Agente de Cotação, dividido entre o botão do topo (TopoSemAgente), a gaveta
// (CriarOAgente, montada pelo SemAgente) e o aviso do 409 (AvisoJaExistia).
function useCriar() {
  const { agente, trocar, lerCotacoes } = useAgenteDaCotacao();
  // A gaveta "Criar o Agente de Cotação" aberta.
  const criando = ref(false);
  // O agente que o 409 devolveu. O aviso ("o que você escreveu não foi usado") vale enquanto a tela mostra esse
  // mesmo agente: alterou (o servidor devolve outro objeto), o aviso sai sozinho (#3574).
  const existente = shallowRef(null);
  const jaExistia = computed(
    () => Boolean(existente.value) && existente.value === agente.value
  );

  // Criou (201) ou já existia (409, que traz o agente que existe): a tela passa a mostrar esse agente.
  const chegou = (payload, { existia = false } = {}) => {
    if (!payload) return;
    trocar(payload);
    existente.value = existia ? agente.value : null;
    criando.value = false;
    lerCotacoes();
  };

  // O 409 veio sem o agente e a tela o leu de novo: o aviso vale para o que ela leu.
  const marcarExistente = () => {
    existente.value = agente.value;
  };

  return { criando, jaExistia, chegou, marcarExistente };
}

export const useCriarOAgente = createSharedComposable(useCriar);
