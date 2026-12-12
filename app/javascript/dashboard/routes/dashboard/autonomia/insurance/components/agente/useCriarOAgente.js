import { computed, ref, shallowRef } from 'vue';
import { createSharedComposable } from '@vueuse/core';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';

// #3704 PR 2 — o estado da criação do Agente de Cotação, dividido entre o botão do topo (TopoSemAgente), a gaveta
// (CriarOAgente, montada pelo SemAgente) e o aviso no alto da aba depois dela (AvisoDaCriacao).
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
  // O agente que esta tela acabou de criar (201): o aviso de "pronto" vale do mesmo jeito, enquanto é esse agente.
  const criado = shallowRef(null);
  const acabouDeCriar = computed(
    () => Boolean(criado.value) && criado.value === agente.value
  );

  // Criou (201) ou já existia (409, que traz o agente que existe): a tela passa a mostrar esse agente.
  const chegou = (payload, { existia = false } = {}) => {
    if (!payload) return;
    trocar(payload);
    existente.value = existia ? agente.value : null;
    criado.value = existia ? null : agente.value;
    criando.value = false;
    lerCotacoes();
  };

  // O 409 veio sem o agente e a tela o leu de novo: o aviso vale para o que ela leu.
  const marcarExistente = () => {
    existente.value = agente.value;
  };

  return { criando, jaExistia, acabouDeCriar, chegou, marcarExistente };
}

export const useCriarOAgente = createSharedComposable(useCriar);
